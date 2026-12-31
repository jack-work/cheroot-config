import sys

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import deploy_grant_ring as r

NOW, DAY = 1_798_736_400, 86400


def spain(days=None, *waiting):
    until = None if days is None else r.datetime.datetime.fromtimestamp(NOW + days * DAY, r.datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"mode": "holds", "page": "https://keel.test/ci/spain/grant", "grant": until and {"by": "phone", "until": until},
            "waiting": [{"tag": t, "subject": "lane 1: a page", "why": "no grant stands", "ownYes": own} for t, own in waiting]}


class August:
    def __init__(self):
        self.asked, self.open = [], set()

    def ask(self, title, text):
        self.asked.append((title, text))
        self.open.add(len(self.asked))
        return len(self.asked)

    def is_open(self, ref):
        return ref in self.open

    def close(self, ref):
        self.open.remove(ref)


answered = "answered"
W, OWN = ("spain-1", []), ("spain-2", ["kernel"])
for name, looks, asked, left in (
    ("a grant with days to go asks nothing", [(0, spain(5))], [], 0),
    ("a day before the end one question, not two", [(0, spain(0.9)), (0.01, spain(0.9)), (0.5, spain(0.9))], ["ends within a day"], 1),
    ("what waits does not make a second", [(0, spain(None)), (0.1, spain(None, W))], ["No right"], 1),
    ("renewed: the question goes away", [(0, spain(0.9)), (0.1, spain(7))], ["ends within a day"], 0),
    ("the next end asks again", [(0, spain(0.9)), (0.1, spain(7)), (6.5, spain(7))], ["ends within a day"] * 2, 1),
    ("answered in August alone: again after a day, not at once", [(0, spain(None)), answered, (0.1, spain(None)), (0.9, spain(None)), (1.2, spain(None))], ["No right"] * 2, 1),
    ("a change that wants its own yes, under a grant", [(0, spain(5, OWN))], ["one change: spain-2"], 1),
    ("while Spain only says what it would do, nobody asks", [(0, {**spain(None, W), "mode": "says"})], [], 0),
    ("Spain is not read: nothing changes", [(0, spain(None)), (0.1, None)], ["No right"], 1),
):
    state, august = {}, August()
    for look in looks:
        if look is answered:
            august.open.clear()
        else:
            r.tick(state, look[1], NOW + look[0] * DAY, august)
    assert len(august.asked) == len(asked) and all(w in t for w, (t, _) in zip(asked, august.asked)), (name, august.asked)
    assert len(august.open) == left, (name, august.open)
    assert all("https://keel.test/ci/spain/grant" in text and "changes nothing" in text for _, text in august.asked), name
    print("ok", name)
