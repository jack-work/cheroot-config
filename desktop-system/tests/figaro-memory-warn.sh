#!/usr/bin/env bash
# Defends the figaro.service memory warning on a fake cgroup and a stub figaro:
# usage figaro-memory-warn.sh <script>
set -u
script=$1
work=$(mktemp -d)
trap 'kill "$w" 2>/dev/null; rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/cg/tools-aria1" "$work/cg/tools/aria2"
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/figaro" <<EOF
[ ! -e "$work/down" ] || { echo "no daemon"; exit 1; }
printf '%s\n' "\$@" >>"$work/sent"
echo end >>"$work/sent"
EOF
chmod +x "$work/bin/figaro"
export PATH="$work/bin:$PATH"

gib=$((1024 ** 3))
holds() { printf 'inactive_file %s\n' "$(($2 * gib))" >"$work/cg/memory.stat"; echo "$(($1 * gib))" >"$work/cg/memory.current"; sleep 0.6; }
sent() { grep -cx end "$work/sent" 2>/dev/null; }
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

echo $$ >"$work/cg/tools-aria1/cgroup.procs"
echo $$ >"$work/cg/tools/aria2/cgroup.procs"
: >"$work/cg/cgroup.procs"
holds 4 1
bash "$script" "$work/cg" 18G 25G 26G @role 0.1 >"$work/log" 2>&1 &
w=$!
sleep 0.6
check "quiet at 3G" '[ "$(sent)" = 0 ] || [ ! -e "$work/sent" ]'
holds 25 9
check "quiet at 25G when 9G is inactive page cache" '[ ! -e "$work/sent" ]'
touch "$work/down"
holds 19 0
check "figaro does not answer: nothing sent yet" '[ ! -e "$work/sent" ]'
sleep 0.6
check "and the log has the text once and the reason once, not every round" '[ "$(grep -c "holds 19G" "$work/log")" = 1 ] && [ "$(grep -c "not sent.*no daemon" "$work/log")" = 1 ]'
rm "$work/down"
sleep 0.6
check "warns at 19G, below High 25G, once figaro answers" '[ "$(sent)" = 1 ]'
check "and logs once that it went out after failed tries" '[ "$(grep -c "sent now, after failed tries" "$work/log")" = 1 ]'
check "to the role, without waiting for its turn" '[ "$(sed -n 1,4p "$work/sent" | tr "\n" " ")" = "send @role -f -- " ]'
check "names the size, High and Max" 'grep -q "holds 19G .*warning at 18G.* At 25G .* at 26G" "$work/sent"'
check "names the largest process and its aria" 'grep -Eq "^[0-9.]+G [^ ]+ \(pid $$, tools-aria1\)$" "$work/sent"'
check "also when figaro keeps tools in tools/<aria>" 'grep -Eq "^[0-9.]+G [^ ]+ \(pid $$, aria2\)$" "$work/sent"'
holds 20 0
holds 17 0
holds 19 0
check "one warning per climb" '[ "$(sent)" = 1 ]'
holds 10 0
holds 19 0
check "warns again after it fell below 90 percent of the mark" '[ "$(sent)" = 2 ]'
rm "$work/cg/memory.current"
sleep 0.6
check "figaro.service gone: keeps waiting" 'kill -0 "$w"'
holds 10 0
holds 21 0
check "and warns once it is back" '[ "$(sent)" = 3 ]'
exit $fail
