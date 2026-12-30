import json, os, sys

house = os.environ["STUB_HOUSE"]
if sys.argv[1] == "list":
    assert sys.argv[1:] == ["list", "--state", "all", "--json"], sys.argv
    world = json.load(open(house + "/world.json"))
    print(json.dumps({"issues": world["issues"]}))
    sys.exit(world["exit"])
body = sys.stdin.read()
if os.path.exists(house + "/away"):
    sys.exit(7)
with open(house + "/given", "a") as f:
    f.write(body + "\n")
