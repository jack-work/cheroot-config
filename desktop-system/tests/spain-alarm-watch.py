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

OPEN = {"name": "units a.service", "since": START, "at": START + 600, "told": START + 600}
OVER = {**OPEN, "ended": START + 1800}
UNSENT = {**OPEN, "told": None}
ONCE = {"name": "signin-codes", "since": START, "at": START, "told": START, "once": True}
SAID, ENDED = ("Spain's alarm: units a.service, since", "Gluck was told"), ("Spain's alarm is over: units a.service, from",)
for name, looks, want in (
    ("an alarm and its end, once each", [{}, {"1": OPEN}, {"1": OPEN}, {"1": OVER}, {"1": OVER}, {}], [(1, SAID), (3, ENDED)]),
    ("one that never reached Gluck counts", [{}, {"1": UNSENT}], [(1, ("units a.service", "Gluck could NOT be told"))]),
    ("told late, it is not told here again", [{}, {"1": UNSENT}, {"1": OPEN}], [(1, ("could NOT",))]),
    ("begun and over while Merlin was off", [{}, {"1": OVER}], [(1, SAID), (1, ENDED)]),
    ("the first look of all passes on what stands, not what is over", [{"1": OVER, "2": OPEN, "3": ONCE}], [(0, SAID)]),
    ("one without an end", [{}, {"3": ONCE}, {"3": ONCE}], [(1, ("signin-codes, since",))]),
    ("the daemon does not answer", [{}, {"1": OPEN}, {"1": OPEN}, {"1": OPEN}], [(3, SAID)]),
    ("it answers the first and not the second", [{}, {"1": OVER}, {"1": OVER}], [(1, SAID), (2, ENDED)]),
    ("a look that did not read Spain forgets nothing", [{}, {"1": OPEN}, None, {"1": OPEN}], [(1, SAID)]),
):
    deaf = {"the daemon does not answer": {(1, 0), (2, 0)}, "it answers the first and not the second": {(1, 1)}}.get(name, set())
    kept, told = ["{}"], []
    for look, alarms in enumerate(looks):
        tries = iter(range(99))
        state = json.loads(kept[0])

        def tell(who, text):
            if (look, next(tries)) in deaf:
                return False
            told.append((look, who, text))
            return True

        w.pass_on(state, None if alarms is None else START, alarms or {}, tell, "mender", lambda: kept.__setitem__(0, json.dumps(state)))
        if (look, 1) not in deaf:
            kept[0] = json.dumps(state)
    assert len(told) == len(want) and all(t[0] == at and t[1] == "mender" and "\n" not in t[2] and all(p in t[2] for p in parts)
                                          for t, (at, parts) in zip(told, want)), (name, told)
    print("ok", name)

BACK = {"id": "spain-1", "state": "back", "by": "gluck", "subject": "lane 1: a page", "reason": "red: x\nanswers 418"}
GREEN, LATER = {**BACK, "id": "spain-2", "state": "green", "reason": ""}, {**BACK, "id": "spain-3", "state": "green", "reason": ""}
STUCK, FAILED, HELD = {**BACK, "state": "stuck"}, {**BACK, "state": "failed"}, {**BACK, "id": "spain-0", "state": "held"}
WENT = ("spain-1 (by gluck: lane 1: a page) went red and Spain went back by itself. red: x answers 418",)
WELL = ("spain-2 (by gluck", "is green")
for name, looks, want in (
    ("red and back once, the next green once, the one after not", [[], [BACK], [BACK], [BACK, GREEN], [BACK, GREEN, LATER]], [(1, WENT), (3, WELL)]),
    ("both between two looks", [[], [BACK, GREEN]], [(1, WENT), (1, WELL)]),
    ("red and not back", [[], [STUCK]], [(1, ("could NOT go back",))]),
    ("it did not build", [[], [FAILED]], [(1, ("changed nothing",))]),
    ("green after green, and held, say nothing", [[], [GREEN], [GREEN, HELD, LATER]], []),
    ("the first look of all tells no history, but the green after it", [[BACK], [BACK, GREEN]], [(1, WELL)]),
    ("not read forgets nothing", [[], [BACK], None, [BACK]], [(1, WENT)]),
    ("the daemon does not answer: again at the next look", [[], [BACK], [BACK]], [(2, WENT)]),
):
    kept, told = ["{}"], []
    for look, deploys in enumerate(looks):
        state = json.loads(kept[0])

        def tell(who, text):
            if name.startswith("the daemon") and look == 1:
                return False
            told.append((look, who, text))
            return True

        w.pass_deploys_on(state, deploys, tell, "mender", lambda: kept.__setitem__(0, json.dumps(state)))
        kept[0] = json.dumps(state)
    assert len(told) == len(want) and all(t[0] == at and t[1] == "mender" and "\n" not in t[2] and all(p in t[2] for p in parts)
                                          for t, (at, parts) in zip(told, want)), (name, told)
    print("ok", name)

PAGER = '{"couldSend": 5, "alarms": {}}'
for name, out, want in (
    ("both are read", PAGER + "\n" + json.dumps([BACK]), (5, {}, {}, [BACK])),
    ("a Spain without the deploys' file still has its alarm read", PAGER + "\n", (5, {}, {}, None)),
    ("an alarm that is not read leaves the deploys", "\n" + json.dumps([BACK]), (None, {}, {}, [BACK])),
    ("nothing is read", "", (None, {}, {}, None)),
):
    assert w.parsed(out) == want, (name, w.parsed(out))
    print("ok", name)
