#!/usr/bin/env bash
# Defends the heavy wrapper's per-job scratch and core policy with a stub
# systemd-run: usage fleet-heavy-wrapper.sh <wrapper> <env.tsv>
set -u
heavy=$1
table=$2
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/shm"

{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/systemctl" <<'EOF'
if [ -n "${STUB_FAILS:-}" ] && [[ $* == *"$STUB_FAIL_ON"* ]] && [ "$(wc -l <"$STUB_FAILS")" -gt 0 ]; then sed -i 1d "$STUB_FAILS"; [ -z "${STUB_HANGS:-}" ] || exec sleep 30; exit 1; fi
case "$*" in
  *MemoryMax*) echo $((22 * 1024 ** 3)) ;;
  *MemoryCurrent*) echo "${STUB_CURRENT:-0}" ;;
  *ControlGroup*) echo "${STUB_CG-}" ;;
esac
EOF
# Like systemd 261's systemd-run, the stub expands $ syntax in the argv unless
# --expand-environment=no: a whole-word $NAME, ${...} anywhere, and $$ -> $.
{ printf '#!%s\n' "$BASH"; cat; } >"$work/bin/systemd-run" <<'EOF'
expand=yes
while [ $# -gt 0 ]; do case "$1" in --expand-environment=no) expand=no; shift ;; --*) shift ;; *) break ;; esac; done
sd_expand() {
  local a=$1 r= n
  if [[ $a =~ ^\$([A-Za-z_][A-Za-z0-9_]*)$ ]]; then printf '%s' "${!BASH_REMATCH[1]-}"; return; fi
  [[ $a =~ ^\$[0-9]+$ ]] && return
  while [ -n "$a" ]; do
    case $a in
      '$$'*) r+='$'; a=${a:2} ;;
      '${'*'}'*) n=${a#'${'}; n=${n%%'}'*}; a=${a#*'}'}; [[ $n =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && r+=${!n-} ;;
      *) r+=${a:0:1}; a=${a:1} ;;
    esac
  done
  printf '%s' "$r"
}
if [ "$expand" = yes ]; then
  out=()
  for a in "$@"; do out+=("$(sd_expand "$a")"); done
  set -- "${out[@]}"
fi
exec "$@"
EOF
chmod +x "$work/bin/systemctl" "$work/bin/systemd-run"
export PATH="$work/bin:$PATH"
export HEAVY_SCRATCH_ROOT="$work/shm"
export HEAVY_CGROUP_ROOT="$work/cg"
export HEAVY_OWN_CGROUP_FILE="$work/own-cgroup"
echo "0::/user.slice/app.slice/figaro.service" >"$HEAVY_OWN_CGROUP_FILE"
unset TMPDIR GOTMPDIR GOCACHE HEAVY_DISK_TMP HEAVY_GOCACHE HEAVY_PRIORITY HEAVY_LONG

fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
run() { HEAVY_SLOTS_DIR=$(mktemp -d "$work/slots.XXXXXX") bash "$heavy" "$@"; }
probe='printf "%s\n" "TMPDIR=${TMPDIR-}" "GOTMPDIR=${GOTMPDIR-}" "GOCACHE=${GOCACHE-}" "SCRATCH=${HEAVY_SCRATCH_DIR-}" "core=$(ulimit -Sc)/$(ulimit -Hc)"; [ -d "${HEAVY_SCRATCH_DIR:-/nonexistent}" ] && echo live=yes; exit 7'

want=$(printf '%s\n' '$$' 'a$$b' '${x%y}' '$HOME' '${HOME}' '$1')
out=$(run printf '%s\n' '$$' 'a$$b' '${x%y}' '$HOME' '${HOME}' '$1')
check "argv reaches the job byte-exact" '[ "$out" = "$want" ]'
out=$(run bash -c 'v=local; x=a/b; echo "pid=$$ cut=${x%/*} v=${v}"')
check "the job's own \$\$, \${x%y} and \${v} are its shell's" '[[ $out =~ ^pid=[0-9]+\ cut=a\ v=local$ ]]'

rows=0
field() { local v=$1; [ "$v" = - ] && v=; v=${v//@scratch/$scratch}; printf '%s' "${v//@work/$work}"; }
while IFS=$'\t' read -r name envs w_tmp w_gotmp w_gocache w_scratch w_core w_live w_rc; do
  case $name in '#'* | '') continue ;; esac
  rows=$((rows + 1))
  args=()
  [ "$envs" = - ] || for kv in $envs; do args+=("${kv//@work/$work}"); done
  out=$([ ${#args[@]} = 0 ] || export "${args[@]}"; run bash -c "$probe"); rc=$?
  got() { sed -n "s/^$1=//p" <<<"$out"; }
  scratch=$(got SCRATCH)
  live=no; grep -qx live=yes <<<"$out" && live=yes
  bad=
  [ "$w_scratch" != @scratch ] || [[ $scratch == "$work"/shm/heavy.* ]] || bad="$bad SCRATCH=$scratch"
  [ "$(got TMPDIR)" = "$(field "$w_tmp")" ] || bad="$bad TMPDIR=$(got TMPDIR)"
  [ "$(got GOTMPDIR)" = "$(field "$w_gotmp")" ] || bad="$bad GOTMPDIR=$(got GOTMPDIR)"
  [ "$(got GOCACHE)" = "$(field "$w_gocache")" ] || bad="$bad GOCACHE=$(got GOCACHE)"
  [ "$scratch" = "$(field "$w_scratch")" ] || bad="$bad SCRATCH=$scratch"
  [ "$(got core)" = "$w_core" ] || bad="$bad core=$(got core)"
  [ "$live" = "$w_live" ] || bad="$bad live=$live"
  [ "$rc" = "$w_rc" ] || bad="$bad rc=$rc"
  [ -z "$(ls -A "$work/shm")" ] || bad="$bad scratch-left"
  check "env: $name${bad:+ (got$bad)}" '[ -z "$bad" ]'
done <"$table"
check "env table read ($rows rows)" '[ "$rows" -gt 0 ]'

mkdir -m 700 "$work/shm/heavy.1.stale0" "$work/shm/heavy.2.held00"
touch "$work/shm/heavy.1.stale0/f"
(exec 6<"$work/shm/heavy.2.held00"; flock 6; exec sleep 30) &
holder=$!
sleep 0.3
run true
check "unlocked stale scratch swept at start" '[ ! -e "$work/shm/heavy.1.stale0" ]'
check "locked scratch of a live job kept" '[ -d "$work/shm/heavy.2.held00" ]'
kill "$holder"; wait "$holder" 2>/dev/null
run true
check "swept once its job is gone" '[ ! -e "$work/shm/heavy.2.held00" ]'

run bash -c 'cp -r "$1" "$TMPDIR/ro" && chmod -R a-w "$TMPDIR/ro" && [ ! -w "$TMPDIR/ro" ]' _ "${heavy%/*}"; rc=$?
check "job made a read-only tree (a store copy)" '[ $rc = 0 ]'
check "read-only tree removed at exit" '[ -z "$(ls -A "$work/shm")" ]'
mkdir -p "$work/shm/heavy.3.rdonly/d"
touch "$work/shm/heavy.3.rdonly/d/f"
chmod -R a-w "$work/shm/heavy.3.rdonly"
run true 2>"$work/sweep.err"
check "stale read-only scratch swept at start" '[ ! -e "$work/shm/heavy.3.rdonly" ]'
check "sweep prints nothing to the caller" '[ ! -s "$work/sweep.err" ]'

HEAVY_SLOTS_DIR=$work/slots-term setsid bash "$heavy" sleep 30 &
w=$!
for _ in $(seq 50); do [ -n "$(ls -A "$work/shm")" ] && break; sleep 0.1; done
check "scratch exists mid-job" '[ -n "$(ls -A "$work/shm")" ]'
kill -TERM -- "-$w"; wait "$w"; rc=$?
check "SIGTERM to the group: status 143" '[ $rc = 143 ]'
check "SIGTERM to the group removes scratch" '[ -z "$(ls -A "$work/shm")" ]'

for sig in INT:130 HUP:129; do
  HEAVY_SLOTS_DIR=$work/slots-${sig%:*} setsid env --default-signal="${sig%:*}" bash "$heavy" sleep 30 &
  w=$!
  for _ in $(seq 50); do [ -n "$(ls -A "$work/shm")" ] && break; sleep 0.1; done
  kill -"${sig%:*}" -- "-$w"; wait "$w"; rc=$?
  check "SIG${sig%:*} to the group: status ${sig#*:}" '[ $rc = "${sig#*:}" ]'
  check "SIG${sig%:*} to the group removes scratch" '[ -z "$(ls -A "$work/shm")" ]'
done

ran=$work/ran
HEAVY_SCRATCH_ROOT=$work/absent run touch "$ran" 2>/dev/null; rc=$?
check "scratch root absent: refused with status 2" '[ $rc = 2 ]'
check "scratch root absent: the job never ran" '[ ! -e "$ran" ]'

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

HEAVY_SLOTS_DIR=$work/slots-fd6 bash "$heavy" bash -c 'exec 6>/dev/null; exec sleep 4' &
w=$!
for _ in $(seq 50); do job=$(pgrep -P "$w" -x sleep) && break; sleep 0.1; done
kill -KILL "$w"; wait "$w" 2>/dev/null
HEAVY_SLOTS_DIR=$work/slots-fd6b bash "$heavy" true
check "job reusing fd 6 keeps its scratch locked" '[ -n "$(ls -A "$work/shm")" ]'
while kill -0 "$job" 2>/dev/null; do sleep 0.2; done
HEAVY_SLOTS_DIR=$work/slots-fd6c bash "$heavy" true

mkdir -m 700 "$work/shm/heavy.cache" "$work/shm/heavy.4.toolong"
run true
check "sweep leaves dirs not in the wrapper's mktemp shape" '[ -d "$work/shm/heavy.cache" ] && [ -d "$work/shm/heavy.4.toolong" ]'
rmdir "$work/shm/heavy.cache" "$work/shm/heavy.4.toolong"

# Admission, on a fake cgroup tree with the slice's Max at 22 GiB. The live jobs
# have no trace but their scopes: what a wrapper sees once the 120 s start gap
# has passed.
gib=$((1024 ** 3))
slice() { rm -rf "$work/cg"; mkdir -p "$work/cg/slice"; printf 'anon 0\nshmem %s\n' "$(($1 * gib))" >"$work/cg/slice/memory.stat"; }
scope() { local d=$work/cg/slice/$1.scope; mkdir -p "$d"; echo "$2" >"$d/memory.max"; echo "$(($3 * gib))" >"$d/memory.current"; printf 'anon 0\nshmem %s\n' "$(($4 * gib))" >"$d/memory.stat"; }
admits() { rm -f "$ran"; HEAVY_MEM=$1 STUB_CG=/slice HEAVY_SLOTS_DIR=$(mktemp -d "$work/slots.XXXXXX") timeout 2 bash "$heavy" touch "$ran" 2>"$work/admit.err"; [ -e "$ran" ]; }
waits() { ! admits "$1" && grep -q 'waiting for memory' "$work/admit.err"; }

slice 0
check "idle slice: a 22G ask starts" 'admits 22G'
check "an ask over the slice's Max is refused" '! admits 23G && grep -q "over .* MemoryMax" "$work/admit.err"'
scope a $((8 * gib)) 1 0
scope b $((8 * gib)) 1 0
check "two live 8G jobs that use 1G each: a third 8G waits" 'STUB_CURRENT=$((2 * gib)) waits 8G'
check "two live 8G jobs: a 6G starts" 'admits 6G'
rm -rf "$work/cg/slice/b.scope"
check "a job's ask is free once its scope is gone" 'admits 8G'
slice 0
check "page cache left in the slice holds nobody back" 'STUB_CURRENT=$((20 * gib)) admits 8G'
slice 10
check "tmpfs left by no live job counts" 'waits 13G && admits 12G'
slice 4
scope a $((8 * gib)) 5 4
check "a live job's tmpfs is inside its ask, not counted twice" 'admits 14G'
scope b max 9 0
check "a scope without a limit counts as what it uses" 'waits 6G && admits 5G'
slice 0
scope a $((22 * gib)) 1 0
slots=$(mktemp -d "$work/slots.XXXXXX")
read -r up _ </proc/uptime
echo $((10#${up/./} - 11900)) >"$slots/last-start-cs"
HEAVY_MEM=1G STUB_CG=/slice HEAVY_SLOTS_DIR=$slots timeout 8 bash "$heavy" true 2>"$work/admit.err"
check "held by the start gap, then by memory: says each once" '[ "$(cut -d: -f2 "$work/admit.err" | tr "\n" ",")" = " waiting for the shared 120 s start gap, waiting for memory," ]'
slice 0
export HEAVY_RETRY_SEC=0.05 HEAVY_QUERY_SEC=0.2 STUB_FAILS=$work/fails
for STUB_FAIL_ON in MemoryMax ControlGroup; do
  export STUB_FAIL_ON
  seq 5 >"$STUB_FAILS"
  check "$STUB_FAIL_ON unreadable for a while: said once, then the job starts" 'admits 1G && [ "$(grep -c "trying again" "$work/admit.err")" = 1 ]'
  seq 99 >"$STUB_FAILS"
  check "$STUB_FAIL_ON unreadable 12 times: refused, the job never ran" '! admits 1G && grep -q "giving up" "$work/admit.err" && [ "$(wc -l <"$STUB_FAILS")" = 87 ]'
  seq 2 >"$STUB_FAILS"
  check "$STUB_FAIL_ON: a systemctl that hangs is cut off and tried again" 'STUB_HANGS=1 admits 1G'
done
unset STUB_FAILS STUB_FAIL_ON

echo "0::/user.slice/fleet.slice/fleet-heavy.slice/run-1.scope/sub" >"$HEAVY_OWN_CGROUP_FILE"
for class in HEAVY_NONE HEAVY_LONG HEAVY_PRIORITY; do
  rm -f "$ran"
  (export $class=1; HEAVY_SLOTS_DIR=$(mktemp -d "$work/slots.XXXXXX") timeout 2 bash "$heavy" touch "$ran") 2>"$work/nested.err"; rc=$?
  check "called from inside a heavy job ($class): refused at once, the job never ran" '[ $rc = 2 ] && [ ! -e "$ran" ] && grep -q "already inside a heavy job" "$work/nested.err"'
done
echo "0::/user.slice/not-fleet-heavy.slice/run-1.scope" >"$HEAVY_OWN_CGROUP_FILE"
run touch "$ran"
check "a slice whose name only ends the same is not a heavy job" '[ -e "$ran" ]'

exit $fail
