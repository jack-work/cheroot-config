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
