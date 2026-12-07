import http.server
import json
import os
import re
import shlex
import socketserver
import subprocess
import socket
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ["KEEL_DOOR_BASE"]
SOCKET = os.environ["KEEL_DOOR_SOCKET"]
TOKEN_COMMAND = shlex.split(os.environ.get("KEEL_DOOR_TOKEN_COMMAND", ""))
CLIENT_ID = os.environ.get("KEEL_DOOR_CLIENT_ID", "")
TOKEN_URL = os.environ.get("KEEL_DOOR_TOKEN_URL", "")
SECRET_NAME = "client-secret"
TOKEN_MARGIN = 60
REPOS = set(filter(None, os.environ["KEEL_DOOR_REPOS"].split(",")))
UPSTREAM_TIMEOUT = 90
DOC_REV = re.compile(r"/api/r/([A-Za-z0-9._-]+)/log"
                     r"\?n=1&path=((?:[A-Za-z0-9._~+-]|%[0-9A-F]{2})+)"
                     r"&rev=HEAD")
ALLOWED = [
    re.compile(r"/api/r/([A-Za-z0-9._-]+)/threads(\?.*)?"),
    re.compile(r"/api/v1/r/([A-Za-z0-9._-]+)/events(\?.*)?"),
    DOC_REV,
]
PATHSPEC_MAGIC = set("*?[]\\")


def literal_repo_path(doc):
    try:
        path = urllib.parse.unquote_plus(doc, errors="strict")
    except UnicodeDecodeError:
        return False
    if path.startswith(":") or not PATHSPEC_MAGIC.isdisjoint(path):
        return False
    parts = path.split("/")
    return all(p not in ("", ".", "..") and "\0" not in p for p in parts)


def route(path):
    m = next(filter(None, (r.fullmatch(path) for r in ALLOWED)), None)
    if m and m.re is DOC_REV and not literal_repo_path(m.group(2)):
        return None
    return m


class KeepRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(KeepRedirects)


def command_token():
    out = subprocess.run(TOKEN_COMMAND, capture_output=True, text=True,
                         timeout=20)
    tok = out.stdout.strip()
    if out.returncode != 0 or not tok or "\n" in tok:
        raise RuntimeError(f"token command failed (exit {out.returncode})")
    return tok


class ClientCredentials:
    def __init__(self):
        self.lock = threading.Lock()
        self.bearer = None
        self.expires = 0.0

    def secret(self):
        creds = os.environ.get("CREDENTIALS_DIRECTORY")
        if not creds:
            raise RuntimeError("no CREDENTIALS_DIRECTORY for the secret")
        with open(os.path.join(creds, SECRET_NAME)) as f:
            value = f.read().strip()
        if not value:
            raise RuntimeError("the client secret credential is empty")
        return value

    def mint(self):
        body = urllib.parse.urlencode({
            "grant_type": "client_credentials",
            "client_id": CLIENT_ID,
            "client_secret": self.secret(),
        }).encode()
        req = urllib.request.Request(TOKEN_URL, data=body, headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "ebac-keel-door/1",
        })
        try:
            with OPENER.open(req, timeout=20) as r:
                reply = json.load(r)
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"token endpoint answered {e.code}") from None
        bearer = reply.get("access_token")
        if not isinstance(bearer, str) or not bearer or "\n" in bearer:
            raise RuntimeError("token endpoint gave no access_token")
        life = reply.get("expires_in")
        life = life if isinstance(life, (int, float)) and life > 0 else 300
        return bearer, time.monotonic() + life

    def __call__(self):
        with self.lock:
            stale = time.monotonic() > self.expires - TOKEN_MARGIN
            if self.bearer is None or stale:
                self.bearer, self.expires = self.mint()
            return self.bearer


token = ClientCredentials() if CLIENT_ID else command_token


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def address_string(self):
        return "unix"

    def log_message(self, fmt, *args):
        sys.stderr.write("keel-door: " + (fmt % args) + "\n")

    def reply(self, code, ctype, body):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def deny(self, code, msg):
        self.reply(code, "text/plain", msg.encode())

    def do_GET(self):
        m = route(self.path)
        if not m:
            return self.deny(403, "keel-door: only threads, events and doc "
                             "revision reads")
        if m.group(1) not in REPOS:
            return self.deny(403, "keel-door: repo not allowed")
        try:
            req = urllib.request.Request(BASE + self.path, headers={
                "Authorization": "Bearer " + token(),
                "User-Agent": "ebac-keel-door/1",
            })
            with OPENER.open(req, timeout=UPSTREAM_TIMEOUT) as r:
                code = r.status
                ctype = r.headers.get("Content-Type", "application/json")
                body = r.read()
        except urllib.error.HTTPError as e:
            code = e.code
            ctype = e.headers.get("Content-Type", "text/plain")
            body = e.read()
        except Exception as e:
            self.log_message("upstream failed: %s %s", type(e).__name__,
                             str(e)[:160])
            return self.deny(502, f"keel-door: {type(e).__name__}")
        self.reply(code, ctype, body)

    def do_POST(self):
        self.deny(405, "keel-door: read only")

    do_PUT = do_DELETE = do_PATCH = do_POST


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True


def activated():
    return (os.environ.get("LISTEN_PID") == str(os.getpid())
            and os.environ.get("LISTEN_FDS") == "1")


def main():
    if bool(CLIENT_ID) == bool(TOKEN_COMMAND):
        sys.exit("keel-door: set KEEL_DOOR_CLIENT_ID"
                 " or KEEL_DOOR_TOKEN_COMMAND")
    if CLIENT_ID and not TOKEN_URL:
        sys.exit("keel-door: KEEL_DOOR_CLIENT_ID needs KEEL_DOOR_TOKEN_URL")
    if activated():
        server = Server(SOCKET, Handler, bind_and_activate=False)
        server.socket = socket.socket(fileno=3)
    else:
        try:
            os.unlink(SOCKET)
        except FileNotFoundError:
            pass
        server = Server(SOCKET, Handler)
        os.chmod(SOCKET, 0o600)
    server.serve_forever()


if __name__ == "__main__":
    main()
