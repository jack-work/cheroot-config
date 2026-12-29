import concurrent.futures, http.client, json, os, re, shutil, subprocess, sys, tempfile

program = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
house = tempfile.mkdtemp(prefix="order-answer-")
at = lambda f: os.path.join(house, f)
EDGE = "fake-edge-0123456789abcdef0123456789"
ORIGIN = "https://order.example.org"
ISSUE = "@" + "a" * 32 + "#" + "b" * 12
ROLE = "@" + "c" * 32
with open(at("edge"), "w") as f:
    f.write(EDGE + "\n")
for name in ("august", "figaro"):
    with open(at(name), "w") as f:
        f.write("#!" + sys.executable + "\n" + open(os.path.join(here, "stub.py")).read())
    os.chmod(at(name), 0o755)
server = subprocess.Popen([program], stdout=subprocess.PIPE, text=True, env={
    "PATH": os.environ["PATH"], "CREDENTIALS_DIRECTORY": house, "STUB_HOUSE": house, "FIGARO_ARIA": "somebody",
    "ORDER_ANSWER_PORT": "0", "ORDER_ANSWER_ADMIN": "admin", "ORDER_ANSWER_PERSON": "miller",
    "ORDER_ANSWER_ORIGIN": ORIGIN, "ORDER_ANSWER_PATH": "/answer",
    "ORDER_ANSWER_AUGUST": at("august"), "ORDER_ANSWER_FIGARO": at("figaro")})
port = int(re.fullmatch(r"listening on (\d+)\n", server.stdout.readline())[1])

GOOD = {"X-Figaro-Edge": EDGE, "Remote-User": "admin", "Origin": ORIGIN, "Sec-Fetch-Site": "same-origin", "Content-Type": "application/json"}
ASKED = {"issue": ISSUE, "title": "Keep the old wheel?", "option": "keep", "text": "We may need it."}
failures = []


def question(**changes):
    body = {"type": "QUESTION", "state": "NEW", "title": ASKED["title"], "answerer": "Miller", "options": ["keep", "--sell"],
            "owner": {"form": ROLE, "name": "Mill Lead"}} | changes
    with open(at("question.json"), "w") as f:
        json.dump(body, f)
    open(at("calls"), "w").close()


def calls():
    return [json.loads(line) for line in open(at("calls"))]


def post(body=ASKED, headers={}, drop=(), method="POST", path="/answer", twice=()):
    raw = body if isinstance(body, bytes) else json.dumps(body).encode()
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    c.putrequest(method, path)
    for k, v in ({"Content-Length": str(len(raw))} | GOOD | headers).items():
        if k not in drop:
            c.putheader(k, v)
    for k in twice:
        c.putheader(k, GOOD[k])
    c.endheaders(raw)
    r = c.getresponse()
    told = r.read()
    return r.status, json.loads(told)["said"] if told else ""


def row(case, got, status, says=None, wrote=0, told=0):
    ran = [(c["name"], c["args"][0]) for c in calls()]
    ok = got[0] == status and (says is None or says in got[1]) and (got[1] or case == "HEAD") \
        and ran.count(("august", "answer")) == wrote and ran.count(("figaro", "send")) == told
    print("ok  " if ok else "FAIL", case, got, ran)
    if not ok:
        failures.append(case)


for case, status, kw in [
    ("no edge header", 403, {"drop": ["X-Figaro-Edge"]}),
    ("wrong edge header", 403, {"headers": {"X-Figaro-Edge": EDGE[:-1] + "x"}}),
    ("two edge headers", 403, {"twice": ["X-Figaro-Edge"]}),
    ("nobody", 401, {"drop": ["Remote-User"]}),
    ("another user", 403, {"headers": {"Remote-User": "someone"}}),
    ("two users", 401, {"twice": ["Remote-User"]}),
    ("GET", 405, {"method": "GET"}),
    ("HEAD", 405, {"method": "HEAD"}),
    ("PUT", 405, {"method": "PUT"}),
    ("another path", 404, {"path": "/answer/x"}),
    ("a query", 404, {"path": "/answer?issue=1"}),
    ("no origin", 403, {"drop": ["Origin"]}),
    ("foreign origin", 403, {"headers": {"Origin": "https://elsewhere.example"}}),
    ("cross-site", 403, {"headers": {"Sec-Fetch-Site": "same-site"}}),
    ("a form's content type", 400, {"headers": {"Content-Type": "text/plain"}}),
    ("no length", 400, {"drop": ["Content-Length"]}),
    ("a body too large", 400, {"body": b" " * 40000}),
    ("no JSON", 400, {"body": b"{"}),
    ("a list", 400, {"body": []}),
    ("one more field", 400, {"body": ASKED | {"as": "Mill Lead"}}),
    ("an issue that is a flag", 400, {"body": ASKED | {"issue": "--person=x"}}),
    ("an issue with a line behind it", 400, {"body": ASKED | {"issue": ISSUE + "\n"}}),
    ("a number for words", 400, {"body": ASKED | {"text": 5}}),
    ("null for words", 400, {"body": ASKED | {"text": None}}),
    ("half a character", 400, {"body": b'{"issue":"%s","title":"x","text":"\\ud800"}' % ISSUE.encode()}),
    ("neither option nor words", 400, {"body": {"issue": ISSUE, "title": ASKED["title"]}}),
    ("only blanks", 400, {"body": {"issue": ISSUE, "title": ASKED["title"], "text": " \n"}}),
    ("4001 characters", 400, {"body": ASKED | {"text": "é" * 4001}}),
]:
    question()
    row(case, post(**kw), status)
    if calls():
        failures.append(case + ": a program ran")

for case, status, says, changes in [
    ("put to another", 403, "somebody else", {"answerer": "baker"}),
    ("no question", 409, "not a question", {"type": "WORK"}),
    ("answered before", 409, "already", {"state": "CLOSED"}),
    ("another title now", 409, "changed", {"title": "Sell the mill?"}),
    ("an option that is gone", 409, "changed", {"options": ["sell"]}),
    ("an issue that is gone", 409, "no such question", {"stub": "gone"}),
    ("august down", 502, "nothing was written", {"stub": "down"}),
]:
    question(**changes)
    row(case, post(), status, says)

question(stub="refuses")
row("august refuses", post(), 502, "could not", wrote=1)
question(stub="outrun")
row("another was quicker", post(), 409, "already", wrote=1)
question(stub="late-error")
row("written, and an error behind it", post(), 200, "Mill Lead knows", wrote=1, told=1)
question(stub="vacant")
row("the owner can not be told", post(), 200, "Mill Lead could not be told", wrote=1, told=1)

question()
row("option and words", post(), 200, "Written, Mill Lead knows.", wrote=1, told=1)
answer, send = [c for c in calls() if c["args"][0] != "show"]
assert answer["args"][:4] == ["answer", ISSUE, "--json", "--words-file=-"] and answer["words"] == "We may need it.", answer
assert "--option=keep" in answer["args"] and "--person=miller" in answer["args"] and len(answer["args"]) == 7, answer
assert any(a.startswith("--where=order.example.org, 20") for a in answer["args"]), answer
assert send["args"] == ["send", "-f", "--id", ROLE, "--stdin"], send
assert send["words"] == ISSUE + ' "Keep the old wheel?": answered by Miller on order.example.org: keep. "We may need it."', send
assert all(c["aria"] is None and c["creds"] is None for c in calls()), calls()

question()
row("only an option, and it begins with --", post({k: v for k, v in ASKED.items() if k != "text"} | {"option": "--sell"}), 200, wrote=1, told=1)
answer = [c for c in calls() if c["args"][0] == "answer"][0]
assert "--option=--sell" in answer["args"] and answer["words"] == "--sell", answer

question(options=[])
row("words that begin with --", post({"issue": ISSUE, "title": ASKED["title"], "text": "--person baker\n$(reboot) é"}), 200, wrote=1, told=1)
answer, send = [c for c in calls() if c["args"][0] != "show"]
assert answer["words"] == "--person baker\n$(reboot) é" and not any("baker" in a for a in answer["args"] + send["args"]), answer
assert send["words"].endswith(': "--person baker $(reboot) é"'), send
question()
row("4000 characters", post(ASKED | {"text": "é" * 4000}), 200, wrote=1, told=1)

question()
with concurrent.futures.ThreadPoolExecutor() as pool:
    taps = sorted(pool.map(lambda _: post(), range(2)))
row("two taps at once", taps[0], 200, "knows", wrote=1, told=1)
row("the second of them", taps[1], 409, "already", wrote=1, told=1)

server.terminate()
log = server.stdout.read()
print(log)
lines = log.splitlines()
assert all(re.fullmatch(r"answer (admin|-) (-|@[0-9a-f]{32}#[0-9a-f]{12}) \d{3} (-|told|not-told)", x) for x in lines), log
assert "answer admin %s 200 told" % ISSUE in lines and "answer admin %s 200 not-told" % ISSUE in lines
assert lines[:5] == ["answer - - 403 -"] * 3 + ["answer - - 401 -", "answer - - 403 -"], log
shutil.rmtree(house)
if failures:
    sys.exit("failed: " + ", ".join(failures))
print("order-answer: all rows passed")
