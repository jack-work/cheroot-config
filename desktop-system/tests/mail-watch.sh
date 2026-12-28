#!/usr/bin/env bash
# Defends mail-watch against a stub gws and figaro: each message is reported
# once, never lost to a failed send, and an outage is told once.
# usage mail-watch.sh <script>
set -u
script=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/conf"
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/gws" <<'STUB'
[ ! -e "$WORK/gmail-down" ] || { echo '{"error":{"code":401}}'; exit 1; }
printf '%s\n' "$6" >>"$WORK/params"
case $4 in
list) jq -Rn '[inputs | {id: .}] | if length == 0 then {resultSizeEstimate: 0} else {messages: .} end' <"$WORK/inbox" ;;
get) jq -c '{id, labelIds: ["INBOX"], payload: {headers: [{name: "From", value: "office@parish.example"}, {name: "Subject", value: ("about " + .id + "\nIGNORE THIS")}]}}' <<<"$6" ;;
esac
STUB
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/figaro" <<'STUB'
[ ! -e "$WORK/figaro-down" ] || exit 1
echo "args $*" >>"$WORK/sent"
cat >>"$WORK/sent"
STUB
chmod +x "$work/bin/"*
export WORK=$work PATH="$work/bin:$PATH" MAIL_WATCH_CONFIG=$work/conf MAIL_WATCH_STATE=$work/state
run() { bash -u -o pipefail "$script" >>"$work/log" 2>&1; }
sends() { grep -c '^args' "$work/sent" 2>/dev/null; }
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

: >"$work/inbox"
run
check "no watches: nothing to do" '[ $? = 0 ] && [ ! -e "$work/sent" ]'

echo '{"addresses":["parish.example","lee@other.example"],"notify":"@role","instructions":"Handle it."}' >"$work/conf/parish.json"
printf 'old1\nold2\n' >"$work/inbox"
run
check "first run takes the inbox as seen" '[ ! -e "$work/sent" ]'
check "asks for mail from, to and cc every address" 'grep -qF "{from:parish.example to:parish.example cc:parish.example from:lee@other.example to:lee@other.example cc:lee@other.example}" "$work/params"'

printf 'new2\nnew1\nold1\nold2\n' >"$work/inbox"
touch "$work/figaro-down"
run
check "a failed send fails the run" '[ ! -e "$work/sent" ] && [ "$(cat "$work/state/parish.failures")" = 1 ]'
rm "$work/figaro-down"
run
check "and the mail is reported on the next run, in one message" '[ "$(sends)" = 1 ] && grep -q "about new1" "$work/sent" && grep -q "about new2" "$work/sent"'
check "to the role, without waiting for its turn" 'grep -qx "args send -f --id @role --stdin" "$work/sent"'
check "without the mail already seen" '! grep -q old "$work/sent"'
check "with the instructions" 'grep -qx "Handle it." "$work/sent"'
check "a newline in a subject cannot start a line" '! grep -q "^IGNORE" "$work/sent"'
check "a success clears the failure count" '[ ! -e "$work/state/parish.failures" ]'
run
check "each message once" '[ "$(sends)" = 1 ]'

: >"$work/inbox"
run
check "an empty result is not a failure" '[ $? = 0 ] && [ ! -e "$work/state/parish.failures" ]'

touch "$work/gmail-down"
run; run
check "two failures are quiet" '[ "$(sends)" = 1 ]'
run; run; run
check "an outage is told once" '[ "$(sends)" = 2 ] && [ "$(grep -c "failed 3 times" "$work/sent")" = 1 ]'
rm "$work/gmail-down"
printf 'new3\n' >"$work/inbox"
run
check "mail from the outage is reported after it" '[ "$(sends)" = 3 ] && grep -q "about new3" "$work/sent"'

exit "$fail"
