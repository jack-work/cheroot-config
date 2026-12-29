import json, os, sys, time

house = os.environ["STUB_HOUSE"]
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
at = lambda f: os.path.join(house, f)
with open(at("question.json")) as f:
    question = json.load(f)
mode = question.pop("stub", "")
words = "" if args[0] == "show" else sys.stdin.read()
with open(at("calls"), "a") as f:
    f.write(json.dumps({"name": name, "args": args, "words": words,
                        "aria": os.environ.get("FIGARO_ARIA"), "creds": os.environ.get("CREDENTIALS_DIRECTORY")}) + "\n")


def keep():
    with open(at("question.new"), "w") as f:
        json.dump(question | ({"stub": mode} if mode else {}), f)
    os.replace(at("question.new"), at("question.json"))


if name == "figaro":
    sys.exit(1 if mode == "vacant" else 0)
if args[0] == "show":
    if mode == "gone":
        sys.exit(5)
    if mode == "down":
        sys.exit(1)
    print(json.dumps({"issue": question}))
    sys.exit(0)
flags = dict(a[2:].split("=", 1) for a in args if a.startswith("--") and "=" in a)
time.sleep(0.3)
if mode == "refuses":
    sys.exit(3)
closed = {"proof": {"kind": "ANSWER", "value": words, "where": flags["where"], "option": flags.get("option")}}
if mode == "outrun":
    closed["proof"]["where"] = "Telegram"
question.update(state="CLOSED", close=closed)
keep()
sys.exit(1 if mode in ("outrun", "late-error") else 0)
