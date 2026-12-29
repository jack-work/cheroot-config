import datetime
import hmac
import http.server
import json
import os
import re
import subprocess
import sys
import threading
import urllib.parse

ISSUE = re.compile(r"@[0-9a-f]{32}#[0-9a-f]{12}")
OWNER = re.compile(r"@[0-9a-f]{32}")
MOST_BYTES = 32 * 1024
MOST_WORDS = 4000
READ_SECONDS = 3
WRITE_SECONDS = 5
TELL_SECONDS = 4
TURN_SECONDS = 3
UNREADABLE = "This request does not read; nothing was written."
CHANGED = "The question has changed; read it again."


class Answered(Exception):
    def __init__(self, status, said):
        super().__init__(said)
        self.status = status
        self.said = said


class Desk:
    def __init__(self, august, figaro, person, place):
        self.august = august
        self.figaro = figaro
        self.person = person
        self.place = place
        self.turn = threading.Lock()
        self.env = {
            k: v
            for k, v in os.environ.items()
            if k not in ("FIGARO_ARIA", "CREDENTIALS_DIRECTORY")
        }

    def run(self, args, seconds, words=""):
        try:
            done = subprocess.run(
                args,
                input=words.encode(),
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                env=self.env,
                timeout=seconds,
            )
        except (OSError, subprocess.TimeoutExpired):
            return None, b""
        return done.returncode, done.stdout

    def question(self, issue):
        code, out = self.run(
            [self.august, "show", issue, "--json"], READ_SECONDS
        )
        if code == 5:
            raise Answered(409, "There is no such question any more.")
        try:
            view = json.loads(out)
            body = view["issue"]
            assert code == 0 and isinstance(body, dict)
            assert OWNER.fullmatch(body["owner"]["form"])
            assert isinstance(body["owner"]["name"], str)
        except (ValueError, KeyError, TypeError, AssertionError):
            raise Answered(502, "August does not answer; nothing was written.")
        return body

    def answer(self, asked):
        if not self.turn.acquire(timeout=TURN_SECONDS):
            raise Answered(
                502, "Another answer is being written; nothing of yours was."
            )
        try:
            question = self.question(asked["issue"])
            self.admit(question, asked)
            self.write(asked)
        finally:
            self.turn.release()
        return question["owner"], self.tell(question, asked)

    def admit(self, question, asked):
        if question.get("type") != "QUESTION":
            raise Answered(409, "This is not a question.")
        if question.get("answerer", "").casefold() != self.person.casefold():
            raise Answered(403, "This question is put to somebody else.")
        if question.get("state") == "CLOSED":
            raise Answered(409, "This question is answered already.")
        if question.get("title") != asked["title"]:
            raise Answered(409, CHANGED)
        if asked["option"] is not None:
            if asked["option"] not in question.get("options", []):
                raise Answered(409, CHANGED)

    def write(self, asked):
        now = datetime.datetime.now().astimezone()
        where = f"{self.place}, {now.isoformat(timespec='microseconds')}"
        args = [
            self.august, "answer", asked["issue"], "--json",
            "--words-file=-", f"--where={where}", f"--person={self.person}",
        ]
        if asked["option"] is not None:
            args.append(f"--option={asked['option']}")
        code, _ = self.run(
            args, WRITE_SECONDS, asked["text"] or asked["option"]
        )
        if code == 0:
            return
        try:
            after = self.question(asked["issue"])
        except Answered:
            raise Answered(
                502, "It is not known whether this was written; look again."
            )
        if after.get("state") != "CLOSED":
            raise Answered(502, "August could not write it.")
        if after.get("close", {}).get("proof", {}).get("where") != where:
            raise Answered(409, "This question is answered already.")

    def tell(self, question, asked):
        parts = []
        if asked["option"] is not None:
            parts.append(asked["option"] + ".")
        if asked["text"]:
            parts.append(f'"{asked["text"]}"')
        line = (
            f'{asked["issue"]} "{question["title"]}": answered by '
            f'{self.person.capitalize()} on {self.place}: {" ".join(parts)}'
        )
        code, _ = self.run(
            [
                self.figaro, "send", "-f",
                "--id", question["owner"]["form"], "--stdin",
            ],
            TELL_SECONDS,
            " ".join(line.split()),
        )
        return code == 0


def wanted(raw):
    try:
        given = json.loads(raw)
        raw.decode().encode()
        json.dumps(given, ensure_ascii=False).encode()
    except (ValueError, RecursionError):
        raise Answered(400, UNREADABLE)
    if not isinstance(given, dict):
        raise Answered(400, UNREADABLE)
    if set(given) - {"issue", "title", "option", "text"}:
        raise Answered(400, UNREADABLE)
    asked = {k: given.get(k) for k in ("issue", "title", "option", "text")}
    for key, value in asked.items():
        absent = value is None and key not in given
        if key in ("option", "text") and absent:
            continue
        if not isinstance(value, str) or "\0" in value or not value.strip():
            raise Answered(400, UNREADABLE)
    if not ISSUE.fullmatch(asked["issue"]):
        raise Answered(400, UNREADABLE)
    if asked["option"] is None and asked["text"] is None:
        raise Answered(400, "There is no answer in it.")
    if len(asked["text"] or "") > MOST_WORDS:
        raise Answered(
            400, f"That is too long: {MOST_WORDS} characters at most."
        )
    return asked


class Door(http.server.BaseHTTPRequestHandler):
    timeout = 10
    desk = None
    edge = b""
    admin = ""
    origin = ""
    where = ""

    def one(self, name):
        values = self.headers.get_all(name, [])
        return values[0] if len(values) == 1 else ""

    def admitted(self):
        edge = self.one("X-Figaro-Edge").encode("latin-1", "replace")
        if not hmac.compare_digest(edge, self.edge):
            raise Answered(403, "This way is closed.")
        user = self.one("Remote-User")
        if not user:
            raise Answered(401, "You are not signed in.")
        if user != self.admin:
            raise Answered(403, "This question is not put to you.")
        if self.path != self.where:
            raise Answered(404, "There is nothing here.")
        if self.command != "POST":
            raise Answered(405, "An answer is sent with POST.")
        if self.one("Origin") != self.origin:
            raise Answered(403, "This did not come from the page.")
        if self.one("Sec-Fetch-Site") not in ("", "same-origin"):
            raise Answered(403, "This did not come from the page.")
        kind = self.one("Content-Type").split(";")[0].strip().lower()
        if kind != "application/json":
            raise Answered(400, UNREADABLE)

    def body(self):
        size = self.one("Content-Length")
        if self.headers.get("Transfer-Encoding"):
            raise Answered(400, UNREADABLE)
        if not re.fullmatch(r"[0-9]{1,9}", size):
            raise Answered(400, UNREADABLE)
        if int(size) > MOST_BYTES:
            raise Answered(400, "That is too long.")
        raw = self.rfile.read(int(size))
        if len(raw) != int(size):
            raise Answered(400, UNREADABLE)
        return raw

    def handle_answer(self):
        name, issue, told = "-", "-", "-"
        try:
            self.admitted()
            name = self.admin
            asked = wanted(self.body())
            issue = asked["issue"]
            owner, knows = self.desk.answer(asked)
            status = 200
            if knows:
                told, said = "told", f"Written, {owner['name']} knows."
            else:
                told = "not-told"
                said = (
                    f"Written. {owner['name']} could not be told; "
                    "the answer stands in the issue."
                )
        except Answered as refused:
            status, said = refused.status, refused.said
        except TimeoutError:
            status, said = 400, UNREADABLE
        print(f"answer {name} {issue} {status} {told}", flush=True)
        self.say(status, said)

    do_GET = do_HEAD = do_POST = do_PUT = handle_answer
    do_PATCH = do_DELETE = do_OPTIONS = handle_answer

    def say(self, status, said):
        out = json.dumps({"said": said}, ensure_ascii=False).encode()
        self.close_connection = True
        try:
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(out)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(out)
        except OSError:
            pass

    def send_error(self, code, message=None, explain=None):
        self.say(code, UNREADABLE)

    def log_message(self, *_):
        pass


def main():
    env = os.environ
    with open(os.path.join(env["CREDENTIALS_DIRECTORY"], "edge"), "rb") as f:
        Door.edge = f.read().strip()
    if len(Door.edge) < 32:
        sys.exit("the edge secret is shorter than 32 bytes")
    Door.admin = env["ORDER_ANSWER_ADMIN"]
    Door.origin = env["ORDER_ANSWER_ORIGIN"]
    Door.where = env["ORDER_ANSWER_PATH"]
    Door.desk = Desk(
        env["ORDER_ANSWER_AUGUST"],
        env["ORDER_ANSWER_FIGARO"],
        env["ORDER_ANSWER_PERSON"],
        urllib.parse.urlsplit(Door.origin).hostname,
    )
    port = int(env["ORDER_ANSWER_PORT"])
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Door)
    print(f"listening on {server.server_address[1]}", flush=True)
    server.serve_forever()


main()
