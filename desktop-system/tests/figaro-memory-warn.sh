#!/usr/bin/env bash
# Defends the figaro.service memory warning on a fake cgroup and a stub figaro:
# usage figaro-memory-warn.sh <script>
set -u
script=$1
work=$(mktemp -d)
trap 'kill "$w" 2>/dev/null; chmod -R u+rwx "$work"; rm -rf "$work"' EXIT
mkdir -p "$work/shm" "$work/proc" "$work/bin" "$work/cg/tools-aria1" "$work/cg/tools/aria2"
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/figaro" <<EOF
[ ! -e "$work/down" ] || { echo "no daemon"; exit 1; }
printf '%s\n' "\$@" >>"$work/sent"
echo end >>"$work/sent"
EOF
chmod +x "$work/bin/figaro"
export PATH="$work/bin:$PATH"
export WARN_SHM_DIR=$work/shm WARN_PROC_DIR=$work/proc

gib=$((1024 ** 3))
tools_high() { echo "$1" >"$work/cg/tools/memory.high"; }
holds() { printf 'inactive_file %s\n' "$(($2 * gib))" >"$work/cg/memory.stat"; echo "$(($1 * gib))" >"$work/cg/memory.current"; sleep 0.6; }
sent() { grep -cx end "$work/sent" 2>/dev/null; }
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

echo $$ >"$work/cg/tools-aria1/cgroup.procs"
echo $$ >"$work/cg/tools/aria2/cgroup.procs"
: >"$work/cg/cgroup.procs"
tools_high $((22 * gib))
holds 4 1
bash "$script" "$work/cg" 18G 22G 26G @role 0.1 5 >"$work/log" 2>&1 &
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
check "warns at 19G, below the tools' 22G, once figaro answers" '[ "$(sent)" = 1 ]'
check "and logs once that it went out after failed tries" '[ "$(grep -c "sent now, after failed tries" "$work/log")" = 1 ]'
check "to the role, without waiting for its turn" '[ "$(sed -n 1,4p "$work/sent" | tr "\n" " ")" = "send @role -f -- " ]'
check "names the size, the tools' High and Max" 'grep -q "holds 19G .*warning at 18G.* tools hold 22G .* at 26G" "$work/sent"'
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

# figaro's parent_memory_high is a hand line in its config.toml. A reading counts
# once it is the same 5 times in a row, here about 0.6 s.
drift() { grep -c 'cheroot declares 22G' "$work/sent"; }
check "tools limit as declared: silent all along" '[ "$(drift)" = 0 ]'
tools_high $((24 * gib)); sleep 0.25; tools_high $((22 * gib)); sleep 1.2
rm "$work/cg/tools/memory.high"; sleep 0.25; tools_high $((22 * gib)); sleep 1.2
check "another value or none for a moment (a daemon restart): silent" '[ "$(drift)" = 0 ]'
tools_high $((24 * gib)); sleep 2
check "another value that stays: one message with both values" '[ "$(drift)" = 1 ] && grep -q "tools at 24G .* declares 22G" "$work/sent"'
rm "$work/cg/tools/memory.high"; sleep 2
check "then no tools limit at all: one more" '[ "$(drift)" = 2 ] && grep -q "no tools cgroup" "$work/sent"'
tools_high $((22 * gib)); sleep 1.2
check "back to the declared value: silent" '[ "$(drift)" = 2 ]'
touch "$work/down"
tools_high max; sleep 1.2
check "not sent: its text and the reason are logged once" '[ "$(grep -c "has no limit (max) on its tools" "$work/log")" = 1 ] && [ "$(grep -c "not sent.*no daemon" "$work/log")" = 2 ]'
rm "$work/down"; sleep 1
check "armed again: no limit (max) is told, once figaro answers" '[ "$(drift)" = 3 ] && grep -q "no limit (max)" "$work/sent"'
tools_high $((22 * gib)); sleep 1.2
rm "$work/cg/memory.current" "$work/cg/tools/memory.high"; sleep 2
check "figaro.service itself gone: silent" '[ "$(drift)" = 3 ]'
kill "$w"

# What the message says about /dev/shm, on a fake directory and a fake /proc.
shm=$work/shm proc=$work/proc
process() { mkdir -p "$proc/$1/fd"; ln -sfn /nowhere "$proc/$1/cwd"; : >"$proc/$1/maps"; echo "$2" >"$proc/$1/comm"; printf 'Name:\t%s\nUid:\t%s\n' "$2" "$UID" >"$proc/$1/status"; }
entry() { mkdir -p "$shm/$1"; head -c "$2K" /dev/zero >"$shm/$1/f"; }
warning() { rm -f "$work/sent"; holds 19 0; bash "$script" "$work/cg" 18G 22G 26G @role 60 >/dev/null 2>&1 & w=$!; for _ in $(seq 60); do [ "$(sent)" = 1 ] && break; sleep 0.1; done; kill "$w"; }
line() { grep "^[0-9.]*[KMG]* $shm/$1 (" "$work/sent"; }

process 11 reader
warning
check "/dev/shm empty: says so" 'grep -q "^It has no entries" "$work/sent" && grep -q "$shm holds .* on the whole box" "$work/sent"'

entry opened 700; entry opened-before 600; entry mapped 500; entry entered 400; entry left 300; entry small 100
process 12 mapper; process 13 shell
ln -s "$shm/opened/f" "$proc/11/fd/3"
echo "7f00-7f01 rw-s 00000000 00:19 9 $shm/mapped/f" >"$proc/12/maps"
ln -sfn "$shm/entered" "$proc/13/cwd"
touch -d '3 hours ago' "$shm/left/f" "$shm/left"
warning
check "an open file holds its entry" 'line opened | grep -q "held by reader (pid 11)$"'
check "a mapping holds its entry" 'line mapped | grep -q "held by mapper (pid 12)$"'
check "a working directory holds its entry" 'line entered | grep -q "held by shell (pid 13)$"'
check "an entry nobody uses, with owner and age" 'line left | grep -q "($(id -un), last written 3h ago): no holder found$" && ! grep -q "could not be read" "$work/sent"'
check "a name that only starts the same is not held" 'line opened-before | grep -q "no holder found"'
check "the five largest, largest first" '[ "$(sed -n "s|^[0-9.]*[KMG]* $shm/\([a-z-]*\) (.*|\1|p" "$work/sent" | tr "\n" " ")" = "opened opened-before mapped entered left " ]'
check "nothing was deleted" '[ "$(ls "$shm" | wc -l)" = 6 ]'

process 14 vault
chmod 000 "$proc/14/fd"
warning
check "a process that cannot be read: said once, by name" '[ "$(grep -c "No holder found is not proof: 1 processes of $(id -un) could not be read: vault$" "$work/sent")" = 1 ]'
check "and a holder that was found stays named" 'line opened | grep -q "held by reader"'

{ printf '#!%s\n' "$BASH"; echo 'exec sleep 30'; } >"$work/bin/du"
chmod +x "$work/bin/du"
export WARN_SCAN_SEC=1
warning
check "a scan that takes too long: the warning goes out without it" 'grep -q "holds 19G" "$work/sent" && grep -q "could not be read within 1 s" "$work/sent"'
exit $fail
