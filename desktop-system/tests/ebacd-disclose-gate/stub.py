import json
import os
import sys

with open(os.environ["STUB_LOG"], "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")
with open(os.environ["STUB_DATA"]) as f:
    data = json.load(f)
args = sys.argv[1:]
if args == ["ls", "--live", "-j"]:
    answer = data["ls"]
elif len(args) == 5 and args[0] == "show" and args[1] == "--critic" and args[3:] == ["--live", "-j"]:
    answer = data["show"].get(args[2], "fail")
else:
    print(f"stub ebac: unexpected {args}", file=sys.stderr)
    sys.exit(2)
if answer == "fail":
    print("ebac: figaro: dial unix /nonexistent: no such file", file=sys.stderr)
    sys.exit(1)
print(json.dumps(answer))
