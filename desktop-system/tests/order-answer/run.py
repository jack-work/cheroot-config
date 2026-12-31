import concurrent.futures, http.client, json, os, re, shutil, subprocess, sys, tempfile

program = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
house = tempfile.mkdtemp(prefix="order-answer-")
at = lambda f: os.path.join(house, f)
EDGE = "fake-edge-0123456789abcdef0123456789"
ORIGIN = "https://order.example.org"
OTHER = "https://tree.example.org"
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
    "ORDER_ANSWER_ORIGINS": ORIGIN + "," + OTHER, "ORDER_ANSWER_PATH": "/answer", "ORDER_ANSWER_PLACE_PATH": "/place", "ORDER_ANSWER_MOVE_PATH": "/move",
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
    ("an issue that is none", 409, "as August wants it: it holds no object", {"stub": "unreadable"}),
    ("options that are a word", 409, "as August wants it: options: wants a list", {"stub": "broken", "options": "keep"}),
    ("an owner that is none", 409, "as August wants it", {"stub": "broken", "owner": 5}),
    ("an answerer that is a number", 409, "as August wants it", {"answerer": 5}),
]:
    question(**changes)
    row(case, post(), status, says)

question(stub="refuses")
row("august refuses", post(), 502, "could not", wrote=1)
question(stub="outrun")
row("another was quicker", post(), 409, "already", wrote=1)
question(stub="late-error")
row("written, and an error behind it", post(), 200, "Mill Lead knows", wrote=1, told=1)
question(stub="broken")
row("another field breaks the spec, and it is written", post(), 200, "Mill Lead knows", wrote=1, told=1)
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

question(owner={"form": "@01234567", "name": "Miller's Seat"})
row("an owner whose form has a short id", post(), 200, "Written, Miller's Seat knows.", wrote=1, told=1)
assert calls()[-1]["args"] == ["send", "-f", "--id", "@01234567", "--stdin"], calls()
question(owner={"form": "@0123456", "name": "Miller's Seat"})
row("an owner whose form is no form", post(), 409, "nothing was written")
question()
row("an answer from the other page", post(headers={"Origin": OTHER}), 200, wrote=1, told=1)
answer, send = [c for c in calls() if c["args"][0] != "show"]
assert any(a.startswith("--where=tree.example.org, 20") for a in answer["args"]) and " on tree.example.org: " in send["words"], (answer, send)

question()
with concurrent.futures.ThreadPoolExecutor() as pool:
    taps = sorted(pool.map(lambda _: post(), range(2)))
row("two taps at once", taps[0], 200, "knows", wrote=1, told=1)
row("the second of them", taps[1], 409, "already", wrote=1, told=1)

FORM, CARD, SEAT, HEAD = "@" + "d" * 32, "0123456789ab", "@" + "1" * 32, "queue:@" + "2" * 32
OTHERS = {"@" + "9" * 32: {"name": "Mill Lead", "places": {CARD: {"x": 5, "y": 5}}}}
AT = {"x": 1, "y": -2.5}


def put(places, **kw):
    return post({"places": places} if isinstance(places, dict) else places, path="/place", **kw)


def forms():
    with open(at("forms.json")) as f:
        return json.load(f)


def looks(held, stub=""):
    open(at("calls"), "w").close()
    with open(at("forms.json"), "w") as f:
        json.dump(OTHERS | ({} if held is None else {FORM: held}) | ({"stub": stub} if stub else {}), f)


HELD = {"name": "comedia looks", "places": {CARD: AT, SEAT: {"x": 7, "y": 7}}}
for case, body, status, kw in [
    ("place: nobody", {CARD: AT}, 401, {"drop": ["Remote-User"]}),
    ("place: another user", {CARD: AT}, 403, {"headers": {"Remote-User": "someone"}}),
    ("place: foreign origin", {CARD: AT}, 403, {"headers": {"Origin": "https://elsewhere.example"}}),
    ("place: GET", {CARD: AT}, 405, {"method": "GET"}),
    ("place: nothing", {}, 400, {}),
    ("place: a list", b'{"places": []}', 400, {}),
    ("place: one more field", b'{"places": {"0123456789ab": null}, "form": "x"}', 400, {}),
    ("place: 501 cards", {"%012x" % n: AT for n in range(501)}, 400, {}),
    ("place: a key of the form itself", {"name": AT}, 400, {}),
    ("place: a key that is a path", {CARD + ".x": AT}, 400, {}),
    ("place: a doubled leaf", {CARD + ">" + CARD: AT}, 400, {}),
    ("place: a key with a line behind it", {CARD + "\n": AT}, 400, {}),
    ("place: only x", {CARD: {"x": 1}}, 400, {}),
    ("place: a third number", {CARD: AT | {"z": 1}}, 400, {}),
    ("place: words", {CARD: {"x": "1", "y": 1}}, 400, {}),
    ("place: true", {CARD: {"x": True, "y": 1}}, 400, {}),
    ("place: NaN", {CARD: {"x": float("nan"), "y": 1}}, 400, {}),
    ("place: no end", b'{"places": {"0123456789ab": {"x": 1e999, "y": 1}}}', 400, {}),
    ("place: too far", {CARD: {"x": 100000.1, "y": 1}}, 400, {}),
    ("place: too many digits", b'{"places": {"0123456789ab": {"x": ' + b"9" * 5000 + b', "y": 1}}}', 400, {}),
]:
    looks(HELD)
    row(case, put(body, **kw), status)
    if calls():
        failures.append(case + ": a program ran")

for case, held, stub, places, status, verbs, after in [
    ("place: the first one makes the form", None, "", {CARD: AT, SEAT: None}, 200, ["ls", "new"], None),
    ("place: nothing to clear makes no form", None, "", {CARD: None}, 200, ["ls"], {}),
    ("place: nothing changed", HELD, "", {CARD: {"x": 1.0, "y": -2.5}, HEAD: None}, 200, ["ls", "show"], HELD["places"]),
    ("place: only what changed", HELD, "", {CARD: AT, SEAT: {"x": 8, "y": 7}, HEAD: AT}, 200, ["ls", "show", "set"],
     {CARD: AT, SEAT: {"x": 8, "y": 7}, HEAD: AT}),
    ("place: a seat with a short id", HELD, "", {"@01234567": AT, "queue:@01234567": AT}, 200, ["ls", "show", "set"],
     HELD["places"] | {"@01234567": AT, "queue:@01234567": AT}),
    ("place: null clears", HELD, "", {CARD: None}, 200, ["ls", "show", "delete"], {SEAT: {"x": 7, "y": 7}}),
    ("place: both", HELD, "", {CARD: None, HEAD: AT}, 200, ["ls", "show", "set", "delete"], {SEAT: {"x": 7, "y": 7}, HEAD: AT}),
    ("place: a form without places", {"name": "comedia looks"}, "", {CARD: AT}, 200, ["ls", "show", "set"], {CARD: AT}),
    ("place: figaro down", HELD, "form down", {CARD: AT}, 502, ["ls"], HELD["places"]),
    ("place: figaro refuses", HELD, "set", {HEAD: AT}, 502, ["ls", "show", "set"], HELD["places"]),
]:
    looks(held, stub)
    row(case, put(places), status)
    ran = [c["args"] for c in calls()]
    now = forms()
    if [a[1] for a in ran] != verbs or any(a[2:3] == ["--id"] and a[3] != FORM for a in ran) or {i: now[i] for i in OTHERS} != OTHERS:
        failures.append(f"{case}: {ran}")
    if after is None:
        assert now["@" + "e" * 32] == {"name": "comedia looks", "places": {CARD: AT}}, now
    elif held is not None and now[FORM] != {"name": "comedia looks", "places": after}:
        failures.append(f"{case}: {now[FORM]}")
    if case.endswith("only what changed"):
        assert json.loads(ran[-1][4]) == {"places": {SEAT: {"x": 8, "y": 7}, HEAD: AT}}, ran

with open(at("forms.json"), "w") as f:
    json.dump({"@" + "6" * 32: {"places": {}}, FORM: HELD}, f)
row("place: beside a form without a name", put({HEAD: AT}), 200, "")
looks(HELD)
row("place: 500 cards", put({"queue:@%032x" % n: {"x": -99999.12345678901, "y": -99999.12345678901} for n in range(500)}), 200)
looks(HELD)
with open(at("forms.json"), "w") as f:
    json.dump({FORM: HELD, "@" + "8" * 32: HELD}, f)
row("place: two forms of that name", put({HEAD: AT}), 502, "two forms")
assert [c["args"][1] for c in calls()] == ["ls"], calls()

UNDER = "@" + "7" * 32 + "#" + "8" * 12
HANG = {"issue": ISSUE, "under": UNDER, "title": ASKED["title"]}
for case, status, says, body, changes, ran in [
    ("move: done", 200, "Moved.", HANG, {"type": "WORK"}, ["show", "move"]),
    ("move: done, and the issue breaks the spec", 200, "Moved.", HANG, {"stub": "broken", "options": "keep", "move": [6, []]}, ["show", "move"]),
    ("move: an issue that is none", 409, "it holds no object", HANG, {"stub": "unreadable"}, ["show"]),
    ("move: another title now", 409, "changed", HANG, {"title": "Sell the mill?"}, ["show"]),
    ("move: the issue is gone", 409, "no such issue", HANG, {"stub": "gone"}, ["show"]),
    ("move: august down", 502, "nothing was written", HANG, {"stub": "down"}, ["show"]),
    ("move: a circle", 409, "circle", HANG, {"move": [3, ["cycle"]]}, ["show", "move"]),
    ("move: not his", 403, "not yours", HANG, {"move": [3, ["wrong_party"]]}, ["show", "move"]),
    ("move: another rule", 409, "does not allow", HANG, {"move": [3, []]}, ["show", "move"]),
    ("move: a closed parent", 409, "closed", HANG, {"move": [2, []]}, ["show", "move"]),
    ("move: others write", 409, "send it again", HANG, {"move": [4, []]}, ["show", "move"]),
    ("move: the parent is gone", 409, "gone", HANG, {"move": [5, []]}, ["show", "move"]),
    ("move: stopped in the middle", 502, "send it again", HANG, {"move": [1, []]}, ["show", "move"]),
    ("move: august says nothing", 502, "send it again", HANG, {"move": ["silent", []]}, ["show", "move"]),
    ("move: under itself", 400, "itself", HANG | {"under": "@" + "5" * 32 + ISSUE[33:]}, {}, []),
    ("move: a parent that is a flag", 400, None, HANG | {"under": "--person=x"}, {}, []),
    ("move: under a seat", 400, None, HANG | {"under": ROLE}, {}, []),
    ("move: no title", 400, None, {k: HANG[k] for k in ("issue", "under")}, {}, []),
    ("move: one more field", 400, None, HANG | {"as": "Mill Lead"}, {}, []),
    ("move: null", 400, None, HANG | {"title": None}, {}, []),
]:
    question(**changes)
    row(case, post(body, path="/move"), status, says)
    if [c["args"][0] for c in calls()] != ran:
        failures.append(f"{case}: {calls()}")
    if ran[1:]:
        assert calls()[1]["args"] == ["move", ISSUE, "--json", "--under=" + UNDER, "--person=miller"], calls()
question()
row("move: another user", post(HANG, path="/move", headers={"Remote-User": "someone"}), 403)
row("move: GET", post(HANG, path="/move", method="GET"), 405)
c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
c.request("POST", "/move", json.dumps(HANG), GOOD)
assert json.loads(c.getresponse().read()) == {"said": "Moved.", "ref": "@" + "f" * 32 + ISSUE[33:], "from_is_free": True}

server.terminate()
log = server.stdout.read()
print(log)
lines = log.splitlines()
assert all(re.fullmatch(r"answer (admin|-) (-|@[0-9a-f]{32}#[0-9a-f]{12}) \d{3} (-|told|not-told)|move (admin|-) (-|@[0-9a-f]{32}#[0-9a-f]{12}) \d{3} (-|moved)|place (admin|-) (-|\d+) \d{3} (-|written|same)", x) for x in lines), log
assert "answer admin %s 200 told" % ISSUE in lines and "answer admin %s 200 not-told" % ISSUE in lines
assert lines[:5] == ["answer - - 403 -"] * 3 + ["answer - - 401 -", "answer - - 403 -"], log
shutil.rmtree(house)
if failures:
    sys.exit("failed: " + ", ".join(failures))
print("order-answer: all rows passed")
