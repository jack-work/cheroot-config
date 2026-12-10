import json
import os
import subprocess
import sys
import tempfile


def run(gate, case):
    want = case["want"]
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        data = os.path.join(tmp, "data.json")
        log = os.path.join(tmp, "calls")
        critics = case.get("critics", [])
        ls = case.get("ls") or {"critics": [{"critic": c["name"], "mode": c.get("row_mode", c["critic"].get("mode", ""))} for c in critics]}
        show = {c["name"]: ({"critic": c["critic"], "snapshot": None} if c.get("show") != "fail" else "fail") for c in critics}
        with open(data, "w") as f:
            json.dump({"ls": ls, "show": show}, f)
        env = {"PATH": os.environ["PATH"], "STUB_DATA": data, "STUB_LOG": log}
        env.update(case.get("env", {}))
        p = subprocess.run([gate], env=env, capture_output=True, text=True)
        calls = []
        if os.path.exists(log):
            with open(log) as f:
                calls = [json.loads(l) for l in f]
        if p.returncode != want["status"]:
            problems.append(f"status {p.returncode}, want {want['status']}")
        if "stderr" in want and want["stderr"] not in p.stderr:
            problems.append(f"stderr {p.stderr!r}, want it to hold {want['stderr']!r}")
        if want.get("stderr_empty") and p.stderr:
            problems.append(f"stderr {p.stderr!r}, want none")
        if calls != want["calls"]:
            problems.append(f"ebac calls {calls}, want {want['calls']}")
    return problems


def main():
    gate, cases_path = sys.argv[1], sys.argv[2]
    with open(cases_path) as f:
        cases = json.load(f)["cases"]
    failed = 0
    for case in cases:
        problems = run(gate, case)
        if problems:
            failed += 1
            print(f"FAIL {case['name']}: " + "; ".join(problems))
        else:
            print(f"ok   {case['name']}")
    print(f"ebacd-disclose-gate: {len(cases) - failed} ok, {failed} FAIL")
    sys.exit(1 if failed else 0)


main()
