import hashlib
import json
import os
import subprocess
import sys
import time

PERSON = os.environ["NOTIFY_READER_PERSON"].lower()
AUGUST = os.environ["NOTIFY_READER_AUGUST"]
FIGARO = os.environ["NOTIFY_READER_FIGARO"]
HAND = json.loads(os.environ["NOTIFY_READER_HAND"])
EVERY = float(os.environ.get("NOTIFY_READER_EVERY", "10"))
AGAIN = float(os.environ.get("NOTIFY_READER_AGAIN", "600"))
SHOWS_A_BROKEN_ISSUE = 6
LONGEST = 4000
long_texts = {}


def whole_text(of):
    if "text_blob" not in of:
        return of.get("text") or ""
    form = of["text_blob"]["blob"]
    if form not in long_texts:
        ran = subprocess.run([FIGARO, "state", "show", form, "-j"],
                             capture_output=True, timeout=30)
        if ran.returncode != 0:
            raise OSError("a long text does not read: %d" % ran.returncode)
        long_texts[form] = json.loads(ran.stdout)["august_blob"]["text"]
    return long_texts[form]


def question_text(issue):
    parts = [whole_text(issue)]
    if issue.get("options"):
        parts.append("Choices: " + ", ".join(issue["options"]))
    return "\n".join(p for p in parts if p)[:LONGEST]


def by_person(who):
    return (who.get("person") or "").lower() == PERSON


def by_owner(who, issue):
    claim = issue.get("claim") or {}
    owner = issue["owner"]["form"]
    holder = (claim.get("by") or {}).get("figaro")
    return (who.get("role") or {}).get("form") == owner or \
        (who.get("figaro") is not None and who.get("figaro") == holder)


def name_of(who, issue):
    return (who.get("role") or {}).get("name") or issue["owner"]["name"]


def answer_to_his_word(issue):
    said = sorted((issue.get("comments") or {}).items(),
                  key=lambda c: (c[1]["at"], c[0]))
    his = [n for n, (_, c) in enumerate(said) if by_person(c["by"])]
    if not his:
        return None
    word, _ = said[his[-1]]
    for answer, comment in said[his[-1] + 1:]:
        if by_owner(comment["by"], issue):
            return word, answer, name_of(comment["by"], issue), comment
    return None


def items(listed):
    out = []
    for entry in listed["issues"]:
        ref, issue = entry["ref"], entry["issue"]
        common = {"title": issue["title"], "tag": ref,
                  "id": ref.partition("#")[2]}
        short = (entry.get("beside") or {}).get("short")
        if short:
            common["short"] = short
        asked = issue["type"] == "QUESTION" and issue["state"] != "CLOSED" \
            and (issue.get("answerer") or "").lower() == PERSON
        if asked:
            out.append(common | {
                "key": "question " + common["id"], "kind": "question",
                "text": question_text(issue),
                "who": name_of(issue["asked"]["by"], issue)})
        answered = answer_to_his_word(issue)
        if answered:
            word, answer, who, comment = answered
            out.append(common | {
                "key": "answer " + common["id"] + " " + word,
                "kind": "answer", "who": who, "word": answer,
                "text": whole_text(comment)[:LONGEST]})
    return sorted(out, key=lambda it: it["key"])


def look():
    ran = subprocess.run([AUGUST, "list", "--state", "all", "--json"],
                         capture_output=True, timeout=120)
    if ran.returncode not in (0, SHOWS_A_BROKEN_ISSUE):
        raise OSError("august list ended with %d" % ran.returncode)
    return items(json.loads(ran.stdout))


def hand_in(body):
    subprocess.run(HAND, input=body, check=True, timeout=60,
                   stdout=subprocess.DEVNULL)


def main():
    told, given, when = "", None, 0.0
    while True:
        try:
            body = json.dumps({"items": look()}).encode()
            digest = hashlib.sha256(body).digest()
            if digest != given or time.monotonic() - when > AGAIN:
                hand_in(body)
                given, when = digest, time.monotonic()
            trouble = ""
        except (OSError, ValueError, KeyError,
                subprocess.SubprocessError) as e:
            trouble = "%s: %s" % (type(e).__name__, e)
        if trouble != told:
            print(trouble or "well again", file=sys.stderr, flush=True)
            told = trouble
        time.sleep(EVERY)


main()
