import json, os, subprocess, sys, tempfile, time

program = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
house = tempfile.mkdtemp(prefix="notify-reader-")
at = lambda f: os.path.join(house, f)
stub = at("stub")
with open(stub, "w") as f:
    f.write("#!" + sys.executable + "\n" + open(os.path.join(here, "stub.py")).read())
os.chmod(stub, 0o755)

LEAD = {"form": "@lead", "name": "Mill Lead"}
WHO = {"miller": {"person": "miller"}, "lead": {"figaro": "f1", "role": LEAD}, "reader": {"figaro": "f2", "role": {"form": "@reader", "name": "Mill Reader"}},
       "holder": {"figaro": "f3"}, "stranger": {"figaro": "f4"}}


def issue(id, *said, type="QUESTION", state="NEW", answerer="Miller", holder=None):
    body = {"id": id, "title": "Title " + id, "type": type, "state": state, "owner": LEAD, "asked": {"by": WHO["lead"]},
            "comments": {f"c{n}": {"at": f"2026-01-01T00:00:{n:02}Z", "by": WHO[who], "text": "x"} for n, who in enumerate(said)}}
    if type == "QUESTION":
        body["answerer"] = answerer
    if holder:
        body["claim"] = {"by": WHO[holder]}
    return {"ref": f"@form#{id}", "issue": body}


CASES = [
    ("a question to him", [issue("a")], ["question a"]),
    ("a question to another", [issue("a", answerer="baker")], []),
    ("an answered question", [issue("a", state="CLOSED")], []),
    ("work is no question", [issue("a", type="WORK")], []),
    ("the owner answers his word", [issue("a", "miller", "lead")], ["answer a c0", "question a"]),
    ("only the first answer to a word counts", [issue("a", "miller", "lead", "lead")], ["answer a c0", "question a"]),
    ("his next word, not answered yet", [issue("a", "miller", "lead", "miller")], ["question a"]),
    ("his next word, answered", [issue("a", "miller", "lead", "miller", "lead")], ["answer a c2", "question a"]),
    ("the holder of work answers", [issue("a", "miller", "holder", type="WORK", state="CLAIMED", holder="holder")], ["answer a c0"]),
    ("another's word is no answer", [issue("a", "miller", "stranger", "reader", type="WORK")], []),
    ("a word before his", [issue("a", "lead", "miller", type="WORK")], []),
]
failures = []


def set_world(issues, exit=0):
    with open(at("new"), "w") as f:
        json.dump({"issues": issues, "exit": exit}, f)
    os.replace(at("new"), at("world.json"))


def given():
    return [json.loads(line) for line in open(at("given"))] if os.path.exists(at("given")) else []


def wait(what, for_=15):
    end = time.monotonic() + for_
    while time.monotonic() < end:
        if what():
            return True
        time.sleep(0.02)
    return False


def row(name, ok, got):
    print(("ok   " if ok else "FAIL ") + name, "" if ok else got, flush=True)
    if not ok:
        failures.append(name)


set_world([issue("start")])
reader = subprocess.Popen([program], stderr=open(at("log"), "w"), env={
    "STUB_HOUSE": house, "NOTIFY_READER_PERSON": "Miller", "NOTIFY_READER_AUGUST": stub, "NOTIFY_READER_FIGARO": stub, "NOTIFY_READER_HAND": json.dumps([stub, "hand"]),
    "NOTIFY_READER_EVERY": "0.05", "NOTIFY_READER_AGAIN": "3600"})
row("the first look is handed in", wait(lambda: len(given()) == 1), given())
for name, issues, want in CASES:
    n = len(given())
    set_world(issues + [issue(f"mark{n}", type="WORK"), issue(f"mark{n}")])
    wait(lambda: len(given()) > n)
    last = given()[-1]["items"]
    got = [it["key"] for it in last if "mark" not in it["key"]]
    row(name, got == want, got)
row("an item is whole", given()[1]["items"][0] == {"title": "Title a", "tag": "@form#a", "id": "a", "key": "question a", "kind": "question", "who": "Mill Lead", "text": ""}, given()[1])

n = len(given())
time.sleep(0.5)
first = next(g["items"][0] for g in given() if g["items"] and g["items"][0]["key"] == "answer a c0")
row("an answer names the comment that answers him", first.get("word") == "c1", first)
row("and it carries that comment's text", first.get("text") == "x", first)
n = len(given())
told = issue("t")
told["issue"] |= {"text": "It turns.", "options": ["Yes", "No"]}
told["beside"] = {"short": "The wheel"}
long = issue("u")
long["issue"]["text_blob"] = {"blob": "@long"}
set_world([told, long])
wait(lambda: len(given()) > n)
got = {it["id"]: (it["text"], it.get("short")) for it in given()[-1]["items"]}
row("a question carries its text, its choices and its short title", got.get("t") == ("It turns.\nChoices: Yes, No", "The wheel"), got)
row("a long text is read from its own form", got.get("u") == ("A long text.", None), got)
n = len(given())
row("the same is not handed in twice", len(given()) == n, given()[n:])
set_world([], exit=1)
time.sleep(0.5)
row("a list that fails is not an empty list", len(given()) == n, given()[n:])
set_world([issue("b")], exit=6)
row("a broken issue stops nothing", wait(lambda: given()[-1]["items"][0]["key"] == "question b"), given()[-1])
open(at("away"), "w").close()
set_world([issue("c")])
time.sleep(0.5)
os.remove(at("away"))
row("what could not be handed in goes later", wait(lambda: given()[-1]["items"][0]["key"] == "question c"), given()[-1])
row("a trouble is said once", open(at("log")).read().count("CalledProcessError") == 1, open(at("log")).read())
reader.terminate()
reader.wait()
if failures:
    sys.exit("failed: " + ", ".join(failures))
