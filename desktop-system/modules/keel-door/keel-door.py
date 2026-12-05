import http.server
import os
import re
import shlex
import socketserver
import subprocess
import sys
import urllib.error
import urllib.request

BASE = os.environ["KEEL_DOOR_BASE"]
SOCKET = os.environ["KEEL_DOOR_SOCKET"]
TOKEN_COMMAND = shlex.split(os.environ["KEEL_DOOR_TOKEN_COMMAND"])
REPOS = set(filter(None, os.environ["KEEL_DOOR_REPOS"].split(",")))
UPSTREAM_TIMEOUT = 90
ALLOWED = [
    re.compile(r"^/api/r/([A-Za-z0-9._-]+)/threads(\?.*)?$"),
    re.compile(r"^/api/v1/r/([A-Za-z0-9._-]+)/events(\?.*)?$"),
]


class KeepRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(KeepRedirects)


def token():
    out = subprocess.run(TOKEN_COMMAND, capture_output=True, text=True,
                         timeout=20)
    tok = out.stdout.strip()
    if out.returncode != 0 or not tok or "\n" in tok:
        raise RuntimeError(f"token command failed (exit {out.returncode})")
    return tok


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
        m = next(filter(None, (r.match(self.path) for r in ALLOWED)), None)
        if not m:
            return self.deny(403, "keel-door: only threads and events reads")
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


try:
    os.unlink(SOCKET)
except FileNotFoundError:
    pass
server = Server(SOCKET, Handler)
os.chmod(SOCKET, 0o600)
server.serve_forever()
