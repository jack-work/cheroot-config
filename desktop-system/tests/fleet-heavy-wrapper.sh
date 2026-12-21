#!/usr/bin/env bash
# Defends the heavy wrapper's per-job scratch and core policy with a stub
# systemd-run: usage fleet-heavy-wrapper.sh <wrapper>
set -u
heavy=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/shm"

{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/systemctl" <<'EOF'
case "$*" in
  *MemoryMax*) echo 27917287424 ;;
  *MemoryCurrent*) echo 0 ;;
esac
EOF
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/systemd-run" <<'EOF'
while [ $# -gt 0 ]; do case "$1" in --*) shift ;; *) break ;; esac; done
exec "$@"
EOF
chmod +x "$work/bin/systemctl" "$work/bin/systemd-run"
export PATH="$work/bin:$PATH"
export HEAVY_SCRATCH_ROOT="$work/shm"
unset TMPDIR GOTMPDIR GOCACHE HEAVY_DISK_TMP HEAVY_GOCACHE HEAVY_PRIORITY HEAVY_LONG

fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
run() { HEAVY_SLOTS_DIR=$(mktemp -d "$work/slots.XXXXXX") bash "$heavy" "$@"; }
probe='printf "%s\n" "TMPDIR=${TMPDIR-}" "GOTMPDIR=${GOTMPDIR-}" "GOCACHE=${GOCACHE-}" "SCRATCH=${HEAVY_SCRATCH_DIR-}" "core=$(ulimit -Sc)/$(ulimit -Hc)"; [ -d "${HEAVY_SCRATCH_DIR:-/nonexistent}" ] && echo live=yes; exit 7'

out=$(run bash -c "$probe"); rc=$?
check "job exit status kept" '[ $rc = 7 ]'
check "cores 0/0 in the job" 'grep -qx "core=0/0" <<<"$out"'
check "TMPDIR is the job scratch" 'grep -q "^TMPDIR=$work/shm/heavy\." <<<"$out"'
check "GOTMPDIR is the job scratch" 'grep -q "^GOTMPDIR=$work/shm/heavy\." <<<"$out"'
check "scratch exists during the job" 'grep -qx live=yes <<<"$out"'
check "GOCACHE untouched by default" 'grep -qx "GOCACHE=" <<<"$out"'
check "scratch removed at exit" '[ -z "$(ls -A "$work/shm")" ]'

out=$(TMPDIR=$work/mine run bash -c "$probe")
check "caller TMPDIR wins" 'grep -qx "TMPDIR=$work/mine" <<<"$out"'
check "GOTMPDIR still scratch beside caller TMPDIR" 'grep -q "^GOTMPDIR=$work/shm/heavy\." <<<"$out"'

out=$(HEAVY_DISK_TMP=1 run bash -c "$probe")
check "HEAVY_DISK_TMP: no scratch" 'grep -qx "TMPDIR=" <<<"$out" && grep -qx "SCRATCH=" <<<"$out"'
check "HEAVY_DISK_TMP: cores still 0/0" 'grep -qx "core=0/0" <<<"$out"'

out=$(HEAVY_GOCACHE=1 run bash -c "$probe")
check "HEAVY_GOCACHE puts GOCACHE in scratch" 'grep -q "^GOCACHE=$work/shm/heavy\..*/go-build$" <<<"$out"'
check "scratch removed after HEAVY_GOCACHE job" '[ -z "$(ls -A "$work/shm")" ]'

mkdir -m 700 "$work/shm/heavy.1.stale" "$work/shm/heavy.2.held"
touch "$work/shm/heavy.1.stale/f"
(exec 6<"$work/shm/heavy.2.held"; flock 6; exec sleep 30) &
holder=$!
sleep 0.3
run true
check "unlocked stale scratch swept at start" '[ ! -e "$work/shm/heavy.1.stale" ]'
check "locked scratch of a live job kept" '[ -d "$work/shm/heavy.2.held" ]'
kill "$holder"; wait "$holder" 2>/dev/null
run true
check "swept once its job is gone" '[ ! -e "$work/shm/heavy.2.held" ]'

HEAVY_SLOTS_DIR=$work/slots-term setsid bash "$heavy" sleep 30 &
w=$!
for _ in $(seq 50); do [ -n "$(ls -A "$work/shm")" ] && break; sleep 0.1; done
check "scratch exists mid-job" '[ -n "$(ls -A "$work/shm")" ]'
kill -TERM -- "-$w"; wait "$w"; rc=$?
check "SIGTERM to the group: status 143" '[ $rc = 143 ]'
check "SIGTERM to the group removes scratch" '[ -z "$(ls -A "$work/shm")" ]'

HEAVY_SLOTS_DIR=$work/slots-stop bash "$heavy" sleep 30 &
w=$!
for _ in $(seq 50); do job=$(pgrep -P "$w" -x sleep) && break; sleep 0.1; done
kill -TERM "$job"; wait "$w"; rc=$?
check "job stopped mid-run: wrapper returns its status" '[ $rc = 143 ]'
check "job stopped mid-run: scratch removed" '[ -z "$(ls -A "$work/shm")" ]'

HEAVY_SLOTS_DIR=$work/slots-wterm bash "$heavy" sleep 2 &
w=$!
for _ in $(seq 50); do job=$(pgrep -P "$w" -x sleep) && break; sleep 0.1; done
kill -TERM "$w"
sleep 0.5
check "SIGTERM to the wrapper alone: job keeps its scratch" 'kill -0 "$job" 2>/dev/null && [ -n "$(ls -A "$work/shm")" ]'
wait "$w"; rc=$?
check "SIGTERM to the wrapper alone: status 143 once the job ends" '[ $rc = 143 ]'
check "SIGTERM to the wrapper alone: scratch removed once the job ends" '[ -z "$(ls -A "$work/shm")" ]'

HEAVY_SLOTS_DIR=$work/slots-kill bash "$heavy" sleep 4 &
w=$!
for _ in $(seq 50); do job=$(pgrep -P "$w" -x sleep) && break; sleep 0.1; done
kill -KILL "$w"; wait "$w" 2>/dev/null
check "wrapper killed: scratch kept while its job lives" '[ -n "$(ls -A "$work/shm")" ]'
HEAVY_SLOTS_DIR=$work/slots-kill2 bash "$heavy" true
check "wrapper killed: live job's scratch not swept" '[ -n "$(ls -A "$work/shm")" ]'
while kill -0 "$job" 2>/dev/null; do sleep 0.2; done
HEAVY_SLOTS_DIR=$work/slots-kill3 bash "$heavy" true
check "wrapper killed: swept after its job exits" '[ -z "$(ls -A "$work/shm")" ]'

exit $fail
