import json
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import spain_alarm_watch as w

START = 1_800_000_000
for row in json.load(open(sys.argv[2])):
    state, told = {}, []
    for part in row["looks"]:
        for minute in range(part["from"], part["to"] + 1, part["every"]):
            age = minute if part["age"] == "grows" else part["age"]
            now = START + 60 * minute

            def tell(who, text):
                if minute in row.get("deaf", []):
                    return False
                told.append([minute, who, text])
                return True

            state = json.loads(json.dumps(state))
            w.tick(state, now, None if age is None else now - 60 * age, tell, "king", "second")
    assert len(told) == len(row["told"]), (row["name"], told)
    for (minute, who, text), (at, to, part) in zip(told, row["told"]):
        assert (minute, who) == (at, to) and part in text, (row["name"], minute, who, text)
    print("ok", row["name"])

NOT = {"signin-codes": START}
for name, looks, want in (
    ("a check that cannot count: the king once after ten minutes, and once when it can again",
     [(0, NOT), (5, NOT), (10, NOT), (15, NOT), (20, {}), (25, {})], [(10, "king", "signin-codes cannot count since"), (20, "king", "signin-codes can count again")]),
    ("five minutes of it say nothing", [(0, NOT), (5, NOT), (9, {}), (30, {})], []),
    ("a look that did not read Spain ends nothing", [(10, NOT), (15, None), (20, NOT)], [(10, "king", "cannot count")]),
):
    state, told = {}, []
    for minute, blind in looks:
        now = START + 60 * minute
        state = json.loads(json.dumps(state))
        w.tick_uncounted(state, now, None if blind is None else now, blind or {}, lambda who, text: told.append((minute, who, text)) or True, "king")
    assert len(told) == len(want) and all(a[:2] == b[:2] and b[2] in a[2] for a, b in zip(told, want)), (name, told)
    print("ok", name)
