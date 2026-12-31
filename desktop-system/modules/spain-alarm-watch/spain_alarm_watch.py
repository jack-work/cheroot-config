import json
import os
import subprocess
import sys
import time
from pathlib import Path

OLD_AFTER = 60 * 60
BLIND_AFTER = 45 * 60
LOOK_GAP = 15 * 60
SECOND_AFTER = 60 * 60
UNCOUNTED_AFTER = 10 * 60
ENDED = "/var/lib/keel-ci/spain.root/ended.json"
RED = ("back", "stuck", "failed")
GREEN = ("green", "nochange")


def read_spain():
    try:
        p = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "spain",
             f"netmon pager status --json | tr -d '\\n'; echo; cat {ENDED}"],
            capture_output=True, text=True, timeout=40)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None, {}, {}, None
    return parsed(p.stdout)


def parsed(out):
    pager, _, ended = out.partition("\n")
    try:
        read = json.loads(pager)
        could = read["couldSend"]
        alarm = (could, read.get("blind", {}), read.get("alarms", {})) if type(could) in (int, float) else (None, {}, {})
    except (ValueError, KeyError, TypeError):
        alarm = (None, {}, {})
    try:
        deploys = [d for d in json.loads(ended) if isinstance(d["id"], str) and isinstance(d["state"], str)]
    except (ValueError, KeyError, TypeError):
        deploys = None
    return *alarm, deploys


def verdict(state, now, could):
    if now - state.get("looked", 0) > LOOK_GAP:
        state.pop("blindSince", None)
        state.pop("oldSince", None)
    state["looked"] = now
    if could is None:
        state.pop("oldSince", None)
        since = state.setdefault("blindSince", now)
        return "blind" if now - since >= BLIND_AFTER else None
    state.pop("blindSince", None)
    if now - could < OLD_AFTER:
        state.pop("oldSince", None)
        return "well"
    first = "oldSince" not in state
    state.setdefault("oldSince", now)
    return None if first else "old"


def words(kind, now, could):
    if kind == "old":
        return (f"Spain's alarm has not been able to speak for {int((now - could) // 60)} minutes: nothing it finds reaches Gluck. "
                "Look on Spain at netmon pager status and journalctl -u netmon-pager.")
    if kind == "blind":
        return ("Merlin has not been able to read Spain's alarm for 45 minutes. It may be well or dead: nobody knows. "
                "Try ssh spain netmon pager status.")
    return "Spain's alarm can speak again: Merlin has read it."


def tick(state, now, could, tell, king, second):
    kind = verdict(state, now, could)
    told = state.get("told")
    if kind == "well":
        for who in told["to"] if told else []:
            if not tell(who, words("well", now, could)):
                return False
            told["to"] = [w for w in told["to"] if w != who]
        state.pop("told", None)
        return True
    if kind and not told:
        if not tell(king, words(kind, now, could)):
            return False
        state["told"] = {"kind": kind, "at": now, "to": [king]}
    elif kind and second not in told["to"] and now - told["at"] >= SECOND_AFTER:
        if not tell(second, words(kind, now, could) + " The King was told an hour ago."):
            return False
        told["to"].append(second)
    return True


def tick_uncounted(state, now, could, blind, tell, king):
    if could is None:
        return True
    told = state.setdefault("uncounted", [])
    for check in sorted({*blind, *told}):
        if check in blind and check not in told and now - blind[check] >= UNCOUNTED_AFTER:
            since = time.strftime("%a %H:%M", time.localtime(blind[check]))
            if not tell(king, f"Spain's check {check} cannot count since {since}: what it watches for would not be told. "
                              "Look on Spain at netmon health. Gluck is not told of this."):
                return False
            told.append(check)
        elif check in told and check not in blind:
            if not tell(king, f"Spain's check {check} can count again."):
                return False
            told.remove(check)
    return True


def when(t):
    return time.strftime("%a %H:%M", time.localtime(t))


def pass_on(state, could, alarms, tell, mender, save):
    if could is None:
        return True
    if "passed" not in state:
        state["passed"] = {ident: "over" for ident, a in alarms.items() if a.get("once") or "ended" in a}
    passed = state["passed"]
    for ident in [i for i in passed if i not in alarms]:
        del passed[ident]
    for ident, a in sorted(alarms.items(), key=lambda kv: kv[1]["at"]):
        if ident not in passed:
            heard = f"Gluck was told {when(a['told'])}" if a.get("told") else "Gluck could NOT be told"
            if not tell(mender, f"Spain's alarm: {a['name']}, since {when(a['since'])}. {heard}."):
                return False
            passed[ident] = "over" if a.get("once") else "open"
            save()
        if passed[ident] == "open" and "ended" in a:
            if not tell(mender, f"Spain's alarm is over: {a['name']}, from {when(a['since'])} to {when(a['ended'])}."):
                return False
            passed[ident] = "over"
            save()
    return True


def one_line(text, most):
    return " ".join(str(text or "").split())[:most]


def pass_deploys_on(state, deploys, tell, mender, save):
    if deploys is None:
        return True
    if "deploys" not in state:
        state["deploys"] = {"seen": [d["id"] for d in deploys], "red": bool(deploys) and deploys[-1]["state"] in RED}
    kept = state["deploys"]
    for d in deploys:
        if d["id"] in kept["seen"]:
            continue
        name = f"{d['id']} (by {one_line(d.get('by'), 40)}: {one_line(d.get('subject'), 200)})"
        if d["state"] in RED:
            what = {"back": "went red and Spain went back by itself", "failed": "failed and changed nothing",
                    "stuck": "went red and Spain could NOT go back cleanly, Gluck's phone rings"}[d["state"]]
            if not tell(mender, f"Deploy {name} {what}. {one_line(d.get('reason'), 400)}"):
                return False
            kept["red"] = True
        elif d["state"] in GREEN and kept["red"]:
            if not tell(mender, f"Deploy {name} is green, Spain takes changes again."):
                return False
            kept["red"] = False
        kept["seen"].append(d["id"])
        save()
    kept["seen"] = [i for i in kept["seen"] if i in {d["id"] for d in deploys}]
    return True


def tell_role(who, text):
    try:
        p = subprocess.run(["figaro", "send", "-f", "--id", who, "--stdin"], input=text, text=True,
                           stdout=subprocess.DEVNULL, timeout=60)
        return p.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def main(king, second, mender):
    path = Path(os.environ["STATE_DIRECTORY"]) / "state.json"
    try:
        state = json.loads(path.read_text())
    except (OSError, ValueError):
        state = {}

    def save():
        new = path.with_suffix(".new")
        new.write_text(json.dumps(state))
        new.replace(path)

    could, blind, alarms, deploys = read_spain()
    now = time.time()
    sent = tick(state, now, could, tell_role, king, second)
    sent = tick_uncounted(state, now, could, blind, tell_role, king) and sent
    save()
    sent = pass_on(state, could, alarms, tell_role, mender, save) and sent
    sent = pass_deploys_on(state, deploys, tell_role, mender, save) and sent
    save()
    print("Spain's alarm: " + ("could not look" if could is None else f"could speak {int((now - could) // 60)} min ago")
          + "".join(f", {check} cannot count" for check in blind)
          + (", told " + ", ".join(state["told"]["to"]) if "told" in state else "") + ("" if sent else ", a message did not go out"))
    return 0 if sent else 1


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
