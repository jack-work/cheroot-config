import datetime
import json
import os
import pathlib
import subprocess
import sys
import time

STATE = "/var/lib/keel-ci/spain.root/grants/state.json"
BEFORE = 24 * 3600
AGAIN = 24 * 3600


def read_spain():
    try:
        p = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "spain", f"cat {STATE}"],
                           capture_output=True, text=True, timeout=40)
        grant = json.loads(p.stdout) if p.returncode == 0 else None
        return grant if isinstance(grant, dict) else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def ends(grant):
    until = (grant.get("grant") or {}).get("until")
    return datetime.datetime.fromisoformat(until).timestamp() if until else 0


def question(grant, now):
    until, waiting = ends(grant), grant.get("waiting") or []
    own = [w for w in waiting if w.get("ownYes")]
    if own and until > now:
        title = f"Spain waits for your yes to one change: {own[-1]['tag']}"
    elif until > now:
        title = "The right to change Spain by a tag ends within a day: renew it?"
    else:
        title = "No right to change Spain by a tag stands: give it for a week?"
    text = [f"Sign it on your phone, with your face: {grant['page']}", "An answer here changes nothing on Spain."]
    if until > now:
        text.append(f"The one that stands ends at {grant['grant']['until']}.")
    text += [f"Waiting: {w['tag']}, {' '.join(str(w.get('subject')).split())[:200]}. {w['why']}." for w in waiting]
    if not waiting and until <= now:
        text.append("Nothing waits yet.")
    return title, "\n".join(text)


def due(grant, now):
    if any(w.get("ownYes") for w in grant.get("waiting") or []):
        return True
    return ends(grant) - now < BEFORE


def tick(state, grant, now, august):
    if grant is None:
        return
    if grant.get("mode") != "holds" or not due(grant, now):
        if state.get("open") and august.is_open(state["open"]):
            august.close(state["open"])
        state.clear()
        return
    if state.get("open"):
        if august.is_open(state["open"]):
            return
        state["closed"], state["open"] = state.get("closed") or now, None
    if now - (state.get("closed") or 0) < AGAIN:
        return
    state["open"], state["closed"] = august.ask(*question(grant, now)), None


class August:
    def __init__(self, owner):
        self.owner = owner

    def run(self, *args):
        p = subprocess.run(["august", *args, "--json"], capture_output=True, text=True, timeout=60)
        if p.returncode not in (0, 6):
            raise RuntimeError(f"august {args[0]}: {p.stderr.strip()[:300]}")
        return json.loads(p.stdout)

    def ask(self, title, text):
        return self.run("new", "--type", "question", "--answerer", "gluck", "--for", "gluck", "--owner", self.owner,
                        "--person", "deploy-grant-ring", "--priority", "now", "--title", title, "--text", text)["ref"]

    def is_open(self, ref):
        return self.run("show", ref)["standing"] != "closed"

    def close(self, ref):
        self.run("close", ref, "--person", "deploy-grant-ring", "--result", "obsolete", "--proof", "reason:Spain has the signature")


def main(owner):
    path = pathlib.Path(os.environ["STATE_DIRECTORY"]) / "state.json"
    state = json.loads(path.read_text()) if path.exists() else {}
    grant = read_spain()
    try:
        tick(state, grant, time.time(), August(owner))
    finally:
        new = path.with_suffix(".new")
        new.write_text(json.dumps(state))
        new.replace(path)
    print("Spain's grant could not be read" if grant is None else f"question {state.get('open') or 'none'}")


if __name__ == "__main__":
    main(sys.argv[1])
