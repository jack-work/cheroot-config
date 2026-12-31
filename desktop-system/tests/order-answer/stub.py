import json, os, sys, time

house = os.environ["STUB_HOUSE"]
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
at = lambda f: os.path.join(house, f)
with open(at("question.json")) as f:
    question = json.load(f)
mode = question.pop("stub", "")
words = "" if args[0] in ("show", "form", "move", "deliver") else sys.stdin.read()
with open(at("calls"), "a") as f:
    f.write(json.dumps({"name": name, "args": args, "words": words,
                        "aria": os.environ.get("FIGARO_ARIA"), "creds": os.environ.get("CREDENTIALS_DIRECTORY")}) + "\n")


def keep():
    with open(at("question.new"), "w") as f:
        json.dump(question | ({"stub": mode} if mode else {}), f)
    os.replace(at("question.new"), at("question.json"))


def merge(old, new):
    for k, v in new.items():
        old[k] = merge(old.get(k) or {}, v) if isinstance(v, dict) else v
    return old


if name == "figaro" and args[0] == "form":
    with open(at("forms.json")) as f:
        forms = json.load(f)
    verb, form = args[1], args[3] if args[2] == "--id" else None
    if forms.pop("stub", "") in ("form down", verb):
        sys.exit(1)
    if verb == "ls":
        print(json.dumps([{"id": i} | ({"name": s["name"]} if "name" in s else {}) for i, s in forms.items()]))
    elif verb == "show":
        print(json.dumps(forms[form]))
    else:
        if verb == "new":
            forms["@" + "e" * 32] = json.loads(args[3])
        elif verb == "set":
            merge(forms[form], json.loads(args[4]))
        else:
            for path in args[4].split(","):
                top, key = path.split(".")
                del forms[form][top][key]
        with open(at("forms.json"), "w") as f:
            json.dump(forms, f)
    sys.exit(0)
if name == "figaro":
    sys.exit(1 if mode == "vacant" else 0)
if args[0] == "show":
    if mode == "gone":
        sys.exit(5)
    if mode == "down":
        sys.exit(1)
    if mode == "unreadable":
        print(json.dumps({"error": "x", "exit": 3, "breaks": [{"say": "it holds no object"}]}))
        sys.exit(3)
    broken = {"broken": [{"field": "options", "say": "options: wants a list"}]} if mode == "broken" else {}
    print(json.dumps({"issue": question} | broken))
    sys.exit(6 if broken else 0)
if args[0] == "deliver":
    if mode == "silent":
        sys.exit(1)
    print(json.dumps({"issue": args[1], "told": mode != "vacant", "name": question.get("hearer") or question["owner"]["name"]}))
    sys.exit(0)
if args[0] == "move":
    code, breaks = question.get("move", [0, []])
    done = {"ref": "@" + "f" * 32 + args[1][33:], "from_is_free": True, "issue": question}
    if code == 6:
        print(json.dumps(done | {"broken": [{"say": "x"}]}))
    elif code != "silent":
        print(json.dumps({"error": "x", "exit": code, "breaks": [{"rule": b} for b in breaks]} if code else done))
    sys.exit(1 if code == "silent" else code)
flags = dict(a[2:].split("=", 1) for a in args if a.startswith("--") and "=" in a)
time.sleep(0.3)
if mode == "refuses":
    sys.exit(3)
closed = {"proof": {"kind": "ANSWER", "value": words, "where": flags["where"], "option": flags.get("option")}}
if mode == "outrun":
    closed["proof"]["where"] = "Telegram"
question.update(state="CLOSED", close=closed)
keep()
sys.exit(1 if mode in ("outrun", "late-error") else 6 if mode == "broken" else 0)
