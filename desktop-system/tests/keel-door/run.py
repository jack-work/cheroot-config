import http.server
import importlib.machinery
import importlib.util
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time

BEARER = "synthetic-bearer-4c1e"
GATES = {
    "route": b"keel-door: only ",
    "repo": b"keel-door: repo not allowed",
    "method": b"keel-door: read only",
}


class Upstream(http.server.BaseHTTPRequestHandler):
    seen = []

    def log_message(self, fmt, *args):
        pass

    def do_GET(self):
        auth = self.headers.get("Authorization") == "Bearer " + BEARER
        Upstream.seen.append((self.path, auth))
        body = json.dumps({"path": self.path}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def ask(sock, method, path):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(20)
        s.connect(sock)
        s.sendall(f"{method} {path} HTTP/1.1\r\nHost: keel\r\n"
                  "Connection: close\r\n\r\n".encode())
        raw = b""
        while chunk := s.recv(65536):
            raw += chunk
    head, _, body = raw.partition(b"\r\n\r\n")
    line = head.split(b" ", 2)
    return (int(line[1]) if len(line) > 1 else 0), body


def wait_for(sock, door):
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        if door.poll() is not None:
            sys.exit(f"keel-door exited {door.returncode} before listening")
        try:
            with socket.socket(socket.AF_UNIX) as s:
                s.connect(sock)
            return
        except OSError:
            time.sleep(0.05)
    sys.exit("keel-door never listened")


def check(sock, case):
    want = case["want"]
    method = case.get("method", "GET")
    Upstream.seen.clear()
    status, body = ask(sock, method, case["path"])
    problems = []
    if status != want["status"]:
        problems.append(f"status {status}, want {want['status']}")
    if "forwarded" in want:
        if Upstream.seen != [(want["forwarded"], True)]:
            problems.append(f"upstream saw {Upstream.seen}, "
                            f"want {want['forwarded']!r} with the bearer")
    elif Upstream.seen:
        problems.append(f"upstream saw {Upstream.seen}, want nothing")
    if "gate" in want and GATES[want["gate"]] not in body:
        problems.append(f"body {body[:120]!r}, want the {want['gate']} gate")
    return problems


def load_route(door_bin):
    loader = importlib.machinery.SourceFileLoader("keel_door", door_bin)
    module = importlib.util.module_from_spec(
        importlib.util.spec_from_loader("keel_door", loader))
    loader.exec_module(module)
    return module.route


def check_route(route, case):
    m = route(case["path"])
    got = m.group(1) if m else None
    if got != case["want"]["repo"]:
        return [f"route gave {got!r}, want {case['want']['repo']!r}"]
    return []


def main(door_bin, cases_path):
    with open(cases_path) as f:
        spec = json.load(f)
    upstream = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Upstream)
    threading.Thread(target=upstream.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as tmp:
        sock = os.path.join(tmp, "threads.sock")
        env = {
            "PATH": os.environ.get("PATH", ""),
            "KEEL_DOOR_SOCKET": sock,
            "KEEL_DOOR_BASE": f"http://127.0.0.1:{upstream.server_port}",
            "KEEL_DOOR_TOKEN_COMMAND":
                f"{sys.executable} -c 'print(\"{BEARER}\")'",
            "KEEL_DOOR_REPOS": ",".join(spec["repos"]),
        }
        os.environ.update(env)
        route = load_route(door_bin)
        failed = 0
        for case in spec["route"]:
            problems = check_route(route, case)
            if problems:
                failed += 1
                print(f"FAIL route() {case['name']}: {'; '.join(problems)}")
            else:
                print(f"ok   route() {case['name']}")
        door = subprocess.Popen([door_bin], env=env,
                                stderr=subprocess.DEVNULL)
        try:
            wait_for(sock, door)
            for case in spec["cases"]:
                problems = check(sock, case)
                if problems:
                    failed += 1
                    print(f"FAIL {case['name']}: {'; '.join(problems)}")
                else:
                    print(f"ok   {case['name']}")
        finally:
            door.terminate()
            door.wait(timeout=10)
            upstream.shutdown()
    total = len(spec["route"]) + len(spec["cases"])
    print(f"keel-door: {total - failed} ok, {failed} FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
