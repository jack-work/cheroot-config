import datetime
import hmac
import http.server
import json
import math
import os
import re
import subprocess
import sys
import threading
import urllib.parse

ISSUE = re.compile(r"@[0-9a-f]{32}#[0-9a-f]{12}")
FORM = r"@[0-9a-f]{8}(?:[0-9a-f]{24})?"
OWNER = re.compile(FORM)
CARD = re.compile(rf"[0-9a-f]{{12}}|(?:queue:)?{FORM}|[0-9a-f]{{32}}")
LOOKS = "comedia looks"
MOST_BYTES = 60 * 1000
MOST_WORDS = 4000
MOST_CARDS = 500
FARTHEST = 100000
DONE = (0, 6)
REFUSED = 3
READ_SECONDS = 3
WRITE_SECONDS = 5
MOVE_SECONDS = 11
TELL_SECONDS = 4
TURN_SECONDS = 3
UNREADABLE = "This request does not read; nothing was written."
CHANGED = "The question has changed; read it again."
TITLE_CHANGED = "The issue has changed; read it again."
UNFINISHED = "It is not known whether the move is finished; send it again."
NOT_MOVED = {
    2: "The one it should hang under is closed.",
    4: "Others are writing the same issue; send it again.",
    5: "One of the two issues is gone.",
}
NOT_KEPT = "Figaro does not answer; the places were not kept."


class Answered(Exception):
    def __init__(self, status, said):
        super().__init__(said)
        self.status = status
        self.said = said


def run(args, seconds, words=""):
    env = {
        k: v
        for k, v in os.environ.items()
        if k not in ("FIGARO_ARIA", "CREDENTIALS_DIRECTORY")
    }
    try:
        done = subprocess.run(
            args,
            input=words.encode(),
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            env=env,
            timeout=seconds,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None, b""
    return done.returncode, done.stdout


class Looks:
    def __init__(self, figaro):
        self.figaro = figaro
        self.turn = threading.Lock()

    def read(self, *args):
        code, out = run([self.figaro, "form", *args, "-j"], READ_SECONDS)
        try:
            assert code == 0
            return json.loads(out)
        except (ValueError, AssertionError):
            raise Answered(502, NOT_KEPT)

    def form(self):
        try:
            forms = self.read("ls")
            named = [f["id"] for f in forms if f.get("name") == LOOKS]
            assert all(OWNER.fullmatch(form) for form in named)
        except (AttributeError, KeyError, TypeError, AssertionError):
            raise Answered(502, NOT_KEPT)
        if len(named) > 1:
            raise Answered(
                502, f"There are two forms named {LOOKS}; nothing was kept."
            )
        return named[0] if named else None

    def keep(self, places):
        if not self.turn.acquire(timeout=TURN_SECONDS):
            raise Answered(502, "Other places are being kept; send it again.")
        try:
            return self.write(places)
        finally:
            self.turn.release()

    def write(self, places):
        form = self.form()
        kept = {}
        if form:
            root = self.read("show", "--id", form)
            kept = root.get("places") if isinstance(root, dict) else None
            kept = kept if isinstance(kept, dict) else {}
        moved = {
            card: at
            for card, at in places.items()
            if at is not None and kept.get(card) != at
        }
        gone = [c for c, at in places.items() if at is None and c in kept]
        steps = []
        if moved and not form:
            born = json.dumps({"name": LOOKS, "places": moved})
            steps.append(["new", "-S", born])
        elif moved:
            patch = json.dumps({"places": moved})
            steps.append(["set", "--id", form, patch])
        if gone:
            paths = ",".join(f"places.{card}" for card in gone)
            steps.append(["delete", "--id", form, paths])
        for done, step in enumerate(steps):
            code, _ = run([self.figaro, "form", *step], TELL_SECONDS)
            if code != 0:
                raise Answered(
                    502,
                    "Only a part was kept; send it again." if done
                    else "Figaro could not keep the places; send it again.",
                )
        return bool(steps)


class Desk:
    def __init__(self, august, figaro, person):
        self.august = august
        self.figaro = figaro
        self.person = person
        self.turn = threading.Lock()

    def issue(self, issue, kind="issue"):
        code, out = run(
            [self.august, "show", issue, "--json"], READ_SECONDS
        )
        if code == 5:
            raise Answered(409, f"There is no such {kind} any more.")
        try:
            view = json.loads(out)
            assert code in DONE or code == REFUSED
        except (ValueError, AssertionError):
            raise Answered(502, "August does not answer; nothing was written.")
        try:
            assert code in DONE
            body = view["issue"]
            assert OWNER.fullmatch(body["owner"]["form"])
            assert isinstance(body["owner"]["name"], str)
            if kind == "question":
                assert isinstance(body.get("answerer", ""), str)
                assert isinstance(body.get("options", []), list)
        except (KeyError, TypeError, AttributeError, AssertionError):
            raise Answered(409, spec_broken(view))
        return body

    def question(self, issue):
        return self.issue(issue, "question")

    def move(self, asked):
        if not self.turn.acquire(timeout=TURN_SECONDS):
            raise Answered(502, "Something else is being written; send again.")
        try:
            if self.issue(asked["issue"]).get("title") != asked["title"]:
                raise Answered(409, TITLE_CHANGED)
            code, out = run(
                [
                    self.august, "move", asked["issue"], "--json",
                    f"--under={asked['under']}", f"--person={self.person}",
                ],
                MOVE_SECONDS,
            )
        finally:
            self.turn.release()
        try:
            told = json.loads(out)
            if code in DONE:
                assert ISSUE.fullmatch(told["ref"])
                return told["ref"], told["from_is_free"] is True
            rules = [b["rule"] for b in told.get("breaks") or []]
        except (ValueError, KeyError, TypeError, AssertionError):
            raise Answered(502, UNFINISHED)
        if code == REFUSED and "cycle" in rules:
            raise Answered(409, "It would hang under itself, in a circle.")
        if code == REFUSED and "wrong_party" in rules:
            raise Answered(403, "This issue is not yours to move.")
        if code == REFUSED:
            raise Answered(409, "August does not allow this move.")
        if code in NOT_MOVED:
            raise Answered(409, NOT_MOVED[code])
        raise Answered(502, UNFINISHED)

    def answer(self, asked, place):
        if not self.turn.acquire(timeout=TURN_SECONDS):
            raise Answered(
                502, "Another answer is being written; nothing of yours was."
            )
        try:
            question = self.question(asked["issue"])
            self.admit(question, asked)
            self.write(asked, place)
        finally:
            self.turn.release()
        return question["owner"], self.tell(question, asked, place)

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

    def write(self, asked, place):
        now = datetime.datetime.now().astimezone()
        where = f"{place}, {now.isoformat(timespec='microseconds')}"
        args = [
            self.august, "answer", asked["issue"], "--json",
            "--words-file=-", f"--where={where}", f"--person={self.person}",
        ]
        if asked["option"] is not None:
            args.append(f"--option={asked['option']}")
        code, _ = run(
            args, WRITE_SECONDS, asked["text"] or asked["option"]
        )
        if code in DONE:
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

    def tell(self, question, asked, place):
        parts = []
        if asked["option"] is not None:
            parts.append(asked["option"] + ".")
        if asked["text"]:
            parts.append(f'"{asked["text"]}"')
        line = (
            f'{asked["issue"]} "{question["title"]}": answered by '
            f'{self.person.capitalize()} on {place}: {" ".join(parts)}'
        )
        code, _ = run(
            [
                self.figaro, "send", "-f",
                "--id", question["owner"]["form"], "--stdin",
            ],
            TELL_SECONDS,
            " ".join(line.split()),
        )
        return code == 0


def spec_broken(view):
    said = "This issue is not written as August wants it"
    try:
        return f"{said}: {(view.get('broken') or view['breaks'])[0]['say']}"
    except (AttributeError, KeyError, TypeError, IndexError):
        return f"{said}; nothing was written."


def fields(raw):
    try:
        given = json.loads(raw)
        raw.decode().encode()
        json.dumps(given, ensure_ascii=False).encode()
    except (ValueError, RecursionError):
        raise Answered(400, UNREADABLE)
    if not isinstance(given, dict):
        raise Answered(400, UNREADABLE)
    return given


def placed(raw):
    given = fields(raw)
    places = given.get("places")
    if set(given) != {"places"} or not isinstance(places, dict):
        raise Answered(400, UNREADABLE)
    if not 1 <= len(places) <= MOST_CARDS:
        raise Answered(400, f"1 to {MOST_CARDS} places in one call.")
    for card, at in places.items():
        if not CARD.fullmatch(card):
            raise Answered(400, UNREADABLE)
        if at is None:
            continue
        if not isinstance(at, dict) or set(at) != {"x", "y"}:
            raise Answered(400, UNREADABLE)
        for number in at.values():
            if type(number) not in (int, float) or not math.isfinite(number):
                raise Answered(400, UNREADABLE)
            if abs(number) > FARTHEST:
                raise Answered(400, "That is too far away.")
    return places


def hung(raw):
    given = fields(raw)
    if set(given) != {"issue", "under", "title"}:
        raise Answered(400, UNREADABLE)
    if not all(isinstance(value, str) for value in given.values()):
        raise Answered(400, UNREADABLE)
    if not ISSUE.fullmatch(given["issue"]):
        raise Answered(400, UNREADABLE)
    if not ISSUE.fullmatch(given["under"]):
        raise Answered(400, UNREADABLE)
    if given["issue"][-12:] == given["under"][-12:]:
        raise Answered(400, "An issue does not hang under itself.")
    return given


def wanted(raw):
    given = fields(raw)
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


class Endpoint(http.server.BaseHTTPRequestHandler):
    timeout = 10
    desk = None
    looks = None
    edge = b""
    admin = ""
    origins = ()
    ways = {}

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
        if self.path not in self.ways:
            raise Answered(404, "There is nothing here.")
        if self.command != "POST":
            raise Answered(405, "This is sent with POST.")
        if self.one("Origin") not in self.origins:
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

    def answer(self):
        asked = wanted(self.body())
        self.about = asked["issue"]
        place = urllib.parse.urlsplit(self.one("Origin")).hostname
        owner, knows = self.desk.answer(asked, place)
        if knows:
            self.came = "told"
            return f"Written, {owner['name']} knows."
        self.came = "not-told"
        return (
            f"Written. {owner['name']} could not be told; "
            "the answer stands in the issue."
        )

    def place(self):
        places = placed(self.body())
        self.about = len(places)
        self.came = "written" if self.looks.keep(places) else "same"
        return "Kept."

    def move(self):
        asked = hung(self.body())
        self.about = asked["issue"]
        ref, free = self.desk.move(asked)
        self.came = "moved"
        self.more = {"ref": ref, "from_is_free": free}
        return "Moved."

    def handle_call(self):
        name, self.about, self.came, self.more = "-", "-", "-", {}
        way = self.ways.get(self.path, "answer")
        try:
            self.admitted()
            name = self.admin
            status, said = 200, getattr(self, way)()
        except Answered as refused:
            status, said = refused.status, refused.said
        except TimeoutError:
            status, said = 400, UNREADABLE
        print(f"{way} {name} {self.about} {status} {self.came}", flush=True)
        self.say(status, said, self.more)

    do_GET = do_HEAD = do_POST = do_PUT = handle_call
    do_PATCH = do_DELETE = do_OPTIONS = handle_call

    def say(self, status, said, more={}):
        out = json.dumps({"said": said} | more, ensure_ascii=False).encode()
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
        Endpoint.edge = f.read().strip()
    if len(Endpoint.edge) < 32:
        sys.exit("the edge secret is shorter than 32 bytes")
    Endpoint.admin = env["ORDER_ANSWER_ADMIN"]
    Endpoint.origins = tuple(env["ORDER_ANSWER_ORIGINS"].split(","))
    Endpoint.ways = {
        env["ORDER_ANSWER_PATH"]: "answer",
        env["ORDER_ANSWER_PLACE_PATH"]: "place",
        env["ORDER_ANSWER_MOVE_PATH"]: "move",
    }
    Endpoint.desk = Desk(
        env["ORDER_ANSWER_AUGUST"],
        env["ORDER_ANSWER_FIGARO"],
        env["ORDER_ANSWER_PERSON"],
    )
    Endpoint.looks = Looks(env["ORDER_ANSWER_FIGARO"])
    port = int(env["ORDER_ANSWER_PORT"])
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Endpoint)
    print(f"listening on {server.server_address[1]}", flush=True)
    server.serve_forever()


main()
