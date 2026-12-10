import json
import os
import subprocess
import sys
import tempfile


def run(guard, case):
    want = case["want"]
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        home = os.path.join(tmp, "home")
        os.mkdir(home)
        env = {"PATH": os.environ["PATH"], "HOME": home}
        base = os.path.join(home, ".config")
        if case["layout"] != "home":
            base = os.path.join(tmp, "xdg")
            env["XDG_CONFIG_HOME"] = base
        cdir = os.path.join(base, "ebac")
        os.makedirs(cdir)
        path = os.path.join(cdir, "config.json")
        if not case.get("absent"):
            target = path
            if case["layout"] == "symlink":
                target = os.path.join(tmp, "elsewhere.json")
                os.symlink(target, path)
            with open(target, "w") as f:
                f.write(case["raw"] if "raw" in case else json.dumps(case["content"]))
            os.chmod(target, int(case["file_mode"], 8))
        os.chmod(cdir, int(case["dir_mode"], 8))
        p = subprocess.run([guard], env=env, capture_output=True, text=True)
        os.chmod(cdir, 0o700)
        if p.returncode != want["status"]:
            problems.append(f"status {p.returncode}, want {want['status']}")
        if "stderr" in want and want["stderr"] not in p.stderr:
            problems.append(f"stderr {p.stderr!r}, want it to hold {want['stderr']!r}")
        if want.get("stderr_empty") and p.stderr:
            problems.append(f"stderr {p.stderr!r}, want none")
        for s in want.get("stderr_excludes", []):
            if s in p.stderr:
                problems.append(f"stderr holds {s!r}")
    return problems


def main():
    guard, cases_path = sys.argv[1], sys.argv[2]
    with open(cases_path) as f:
        cases = json.load(f)["cases"]
    failed = 0
    for case in cases:
        problems = run(guard, case)
        if problems:
            failed += 1
            print(f"FAIL {case['name']}: " + "; ".join(problems))
        else:
            print(f"ok   {case['name']}")
    print(f"ebacd-trust-guard: {len(cases) - failed} ok, {failed} FAIL")
    sys.exit(1 if failed else 0)


main()
