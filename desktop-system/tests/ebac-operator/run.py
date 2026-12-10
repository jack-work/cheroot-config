import json
import os
import stat
import subprocess
import sys
import tempfile

FIELDS = ["time", "aria", "pid", "ppid", "chain", "cwd", "verb", "result"]


def own_comm():
    with open("/proc/self/comm") as f:
        return f.read().strip()


def logs_under(root):
    return [os.path.join(d, n) for d, _, names in os.walk(root) for n in names if n == "caller.log"]


def run(wrapper, case):
    want = case["want"]
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "argv")
        home = os.path.join(tmp, "home")
        os.mkdir(home)
        work = os.path.join(tmp, "work dir")
        os.mkdir(work)
        env = {"PATH": "/nonexistent", "STUB_OUT": out}
        state = case.get("state", "xdg")
        log = None
        if state in ("xdg", "xdg-existing"):
            env.update(XDG_STATE_HOME=os.path.join(tmp, "state"), HOME=home)
            log = os.path.join(tmp, "state", "ebac", "caller.log")
            if state == "xdg-existing":
                os.makedirs(os.path.dirname(log))
                os.chmod(os.path.dirname(log), 0o755)
        elif state == "home":
            env.update(HOME=home)
            log = os.path.join(home, ".local", "state", "ebac", "caller.log")
        elif state == "unwritable":
            blocker = os.path.join(tmp, "blocker")
            open(blocker, "w").close()
            env.update(XDG_STATE_HOME=blocker, HOME=home)
        env.update(case.get("env", {}))

        p = subprocess.run([wrapper, *case["args"]], env=env, cwd=work, capture_output=True, text=True)

        argv = None
        if os.path.exists(out):
            with open(out, "rb") as f:
                argv = [a.decode() for a in f.read().split(b"\0")[:-1]]
        if p.returncode != want["status"]:
            problems.append(f"status {p.returncode}, want {want['status']}")
        if argv != want["argv"]:
            problems.append(f"argv {argv!r}, want {want['argv']!r}")
        if "stderr" in want and want["stderr"] not in p.stderr:
            problems.append(f"stderr {p.stderr!r}, want it to hold {want['stderr']!r}")
        if want.get("stderr_empty") and p.stderr:
            problems.append(f"stderr {p.stderr!r}, want none")

        found = logs_under(tmp)
        if want["log"] is None:
            if found:
                problems.append(f"log written at {found}, want none")
            return problems
        if found != [log]:
            return problems + [f"logs {found}, want [{log}]"]
        if stat.S_IMODE(os.stat(log).st_mode) != 0o600:
            problems.append(f"log mode {oct(os.stat(log).st_mode)}, want 0600")
        dir_mode = oct(stat.S_IMODE(os.stat(os.path.dirname(log)).st_mode))
        if dir_mode != want.get("log_dir_mode", "0o700"):
            problems.append(f"log dir mode {dir_mode}, want {want.get('log_dir_mode', '0o700')}")
        with open(log) as f:
            text = f.read()
        lines = text.splitlines()
        if len(lines) != 1:
            return problems + [f"log has {len(lines)} lines, want 1"]
        parts = lines[0].split("\t")
        if len(parts) != len(FIELDS):
            return problems + [f"log line {lines[0]!r} has {len(parts)} fields, want {len(FIELDS)}"]
        row = dict(zip(FIELDS, parts))
        for k, v in want["log"].items():
            if row[k] != v:
                problems.append(f"log {k} {row[k]!r}, want {v!r}")
        if row["ppid"] != str(os.getpid()):
            problems.append(f"log ppid {row['ppid']}, want {os.getpid()}")
        if not row["chain"].startswith(own_comm()):
            problems.append(f"log chain {row['chain']!r} does not start with {own_comm()!r}")
        if row["cwd"] != work:
            problems.append(f"log cwd {row['cwd']!r}, want {work!r}")
        if argv is not None:
            with open(out + ".pid") as f:
                stub_pid = f.read().strip()
            if row["pid"] != stub_pid:
                problems.append(f"log pid {row['pid']}, want ebac's {stub_pid}")
        elif not row["pid"].isdigit():
            problems.append(f"log pid {row['pid']!r}")
        for s in want.get("log_excludes", []):
            if s in text:
                problems.append(f"log holds {s!r}")
    return problems


def main():
    wrapper, cases_path = sys.argv[1], sys.argv[2]
    with open(cases_path) as f:
        cases = json.load(f)["cases"]
    failed = 0
    for case in cases:
        problems = run(wrapper, case)
        if problems:
            failed += 1
            print(f"FAIL {case['name']}: " + "; ".join(problems))
        else:
            print(f"ok   {case['name']}")
    print(f"ebac-operator: {len(cases) - failed} ok, {failed} FAIL")
    sys.exit(1 if failed else 0)


main()
