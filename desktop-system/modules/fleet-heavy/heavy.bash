{
set -u
[ $# -gt 0 ] || { echo "heavy: no command" >&2; exit 2; }
D=${HEAVY_SLOTS_DIR:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/heavy-slots}; mkdir -p "$D"
slice=${HEAVY_SLICE:-fleet-heavy.slice}
mem=${HEAVY_MEM:-8G}
need=$(numfmt --from=iec "$mem") || { echo "heavy: HEAVY_MEM=$mem is not a size" >&2; exit 2; }
cgroup_root=${HEAVY_CGROUP_ROOT:-/sys/fs/cgroup}
own_cgroup=${HEAVY_OWN_CGROUP_FILE:-/proc/self/cgroup}
retry_sec=${HEAVY_RETRY_SEC:-5}
query_sec=${HEAVY_QUERY_SEC:-10}
scratch_root=${HEAVY_SCRATCH_ROOT:-/dev/shm}
if grep -q "/$slice/" "$own_cgroup"; then
  echo "heavy: this is already inside a heavy job; run the command without heavy, it shares that job's HEAVY_MEM" >&2
  exit 2
fi
max=()
if [ -n "${HEAVY_PRIORITY:-}" ]; then class=priority; slots="p1 p2 p3 p4 p5"
elif [ -n "${HEAVY_LONG:-}" ]; then class=long; slots="l1 l2 l3"
else class=normal; slots="s1 s2 s3 s4 s5 s6"; max=(--property=RuntimeMaxSec=${HEAVY_MAX_SEC:-3600}); fi

slice_property() { timeout "$query_sec" systemctl --user show "$slice" -p "$1" --value; }
ceiling() {
  local m
  m=$(slice_property MemoryMax) || return 1
  [ "$m" != infinity ] || m=$(awk '/MemTotal/{print $2*1024}' /proc/meminfo)
  [[ $m =~ ^[0-9]+$ ]] && echo "$m"
}
shmem() { awk '/^shmem /{print $2}' "$1/memory.stat" 2>/dev/null; }
committed() {
  local cg sum=0 stray d ask
  cg=$(slice_property ControlGroup) || return 1
  cg=$cgroup_root$cg
  [ "$cg" != "$cgroup_root" ] && [ -d "$cg" ] || { echo 0; return; }
  stray=$(shmem "$cg"); [ -n "$stray" ] || return 1
  for d in "$cg"/*/; do
    { read -r ask <"$d/memory.max"; } 2>/dev/null || continue
    [ "$ask" != max ] || { read -r ask <"$d/memory.current"; } 2>/dev/null || continue
    sum=$((sum + ask)); stray=$((stray - $(shmem "$d" || echo 0)))
  done
  echo $((sum + (stray > 0 ? stray : 0)))
}
read_slice() {
  local try value
  for try in {1..12}; do
    value=$("$1") && { echo "$value"; return; }
    [ "$try" != 1 ] || echo "heavy: cannot read the memory of $slice, trying again" >&2
    [ "$try" = 12 ] || sleep "$retry_sec"
  done
  echo "heavy: cannot read the memory of $slice, giving up" >&2
  return 1
}
said=
waiting() { [ "$said" = "$1" ] || echo "heavy: waiting for $2" >&2; said=$1; }
priority_waiting() {
  local f
  for f in "$D"/pwait.*; do
    [ -e "$f" ] || continue
    kill -0 "${f##*.}" 2>/dev/null && return 0
    rm -f "$f"
  done
  return 1
}
remove_tree() { chmod -R u+w -- "$1" 2>/dev/null; rm -rf -- "$1"; }
sweep_scratch() {
  local d
  for d in "$scratch_root"/heavy.[0-9]*.??????; do
    [ -d "$d" ] && [ ! -L "$d" ] && [ -O "$d" ] || continue
    exec 5<"$d" || continue
    flock -n 5 && remove_tree "$d"
    exec 5<&-
  done
}
make_scratch() {
  job_tmp=$(mktemp -d "$scratch_root/heavy.$$.XXXXXX") || return 1
  exec {scratch_fd}<"$job_tmp" && flock -n "$scratch_fd" && [ -d "$job_tmp" ] || return 1
  export HEAVY_SCRATCH_DIR="$job_tmp"
  [ -n "${TMPDIR:-}" ] || export TMPDIR="$job_tmp"
  [ -n "${GOTMPDIR:-}" ] || export GOTMPDIR="$job_tmp"
  [ -z "${HEAVY_GOCACHE:-}" ] || export GOCACHE="$job_tmp/go-build"
}

job_tmp=
cleanup() {
  rm -f "$D/pwait.$$"
  [ -z "$job_tmp" ] || remove_tree "$job_tmp"
}
trap cleanup EXIT

ulimit -c 0 && [ "$(ulimit -Sc)" = 0 ] && [ "$(ulimit -Hc)" = 0 ] || { echo 'heavy: cannot set core limits to 0' >&2; exit 2; }

cap=$(read_slice ceiling) || exit 2
[ "$need" -le "$cap" ] || { echo "heavy: HEAVY_MEM=$mem is over $slice's MemoryMax ($cap bytes)" >&2; exit 2; }
[ "$class" = priority ] && : >"$D/pwait.$$"

exec 8>"$D/queue-$class"
flock 8
while :; do
  for s in $slots; do
    exec 9>"$D/$s"
    if flock -n 9; then
      if [ "$class" != priority ] && [ "$(cut -d' ' -f1 /proc/loadavg | cut -d. -f1)" -ge 48 ]; then flock -u 9; exec 9>&-; break; fi
      if [ "$class" != priority ] && priority_waiting; then flock -u 9; exec 9>&-; break; fi
      exec 7>"$D/admit" || exit 2
      flock 7 || exit 2
      read -r tick _ </proc/uptime || exit 2
      now_cs=${tick/./}
      now_cs=$((10#$now_cs))
      if [ -e "$D/last-start-cs" ]; then
        read -r last_cs <"$D/last-start-cs" || exit 2
        [[ $last_cs =~ ^[0-9]{1,16}$ ]] || { echo 'heavy: invalid admission timestamp' >&2; exit 2; }
        elapsed=$((now_cs - 10#$last_cs))
        if (( elapsed >= 0 && elapsed < 12000 )); then
          flock -u 7; exec 7>&-; flock -u 9; exec 9>&-
          waiting gap 'the shared 120 s start gap'
          break
        fi
      fi
      sweep_scratch
      used=$(read_slice committed) || exit 2
      if [ $((used + need)) -gt "$cap" ]; then
        flock -u 7; exec 7>&-; flock -u 9; exec 9>&-
        waiting memory "memory: $used promised to live jobs + $need > $cap in $slice"
        break
      fi
      if [ -z "${HEAVY_DISK_TMP:-}" ]; then
        make_scratch || { echo "heavy: cannot make scratch under $scratch_root" >&2; exit 2; }
      fi
      read -r tick _ </proc/uptime || exit 2
      printf '%s\n' "${tick/./}" >"$D/start.$$" && mv -fT "$D/start.$$" "$D/last-start-cs" || exit 2
      flock -u 7; exec 7>&-
      rm -f "$D/pwait.$$"
      flock -u 8; exec 8>&-
      trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
      systemd-run --user --quiet --expand-environment=no --slice="$slice" --scope "${max[@]}" --property=MemoryMax="$mem" --property=MemorySwapMax=0 $([ "$class" != priority ] && echo nice -n 10) "$@"
      exit $?
    fi
    exec 9>&-
  done
  sleep 5 || exit $?
done
}
