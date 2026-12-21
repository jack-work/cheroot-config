{
set -u
[ $# -gt 0 ] || { echo "heavy: no command" >&2; exit 2; }
D=${HEAVY_SLOTS_DIR:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/heavy-slots}; mkdir -p "$D"
slice=${HEAVY_SLICE:-fleet-heavy.slice}
mem=${HEAVY_MEM:-8G}
need=$(numfmt --from=iec "$mem") || { echo "heavy: HEAVY_MEM=$mem is not a size" >&2; exit 2; }
ramp=${HEAVY_RAMP_SEC:-90}
max=()
if [ -n "${HEAVY_PRIORITY:-}" ]; then class=priority; slots="p1 p2 p3 p4 p5"
elif [ -n "${HEAVY_LONG:-}" ]; then class=long; slots="l1 l2 l3"
else class=normal; slots="s1 s2 s3 s4 s5 s6"; max=(--property=RuntimeMaxSec=${HEAVY_MAX_SEC:-3600}); fi

ceiling() { local m; m=$(systemctl --user show "$slice" -p MemoryMax --value); [ "$m" = infinity ] && m=$(awk '/MemTotal/{print $2*1024}' /proc/meminfo); echo "$m"; }
current() { local c; c=$(systemctl --user show "$slice" -p MemoryCurrent --value); [[ "$c" =~ ^[0-9]+$ ]] || c=0; echo "$c"; }
reserved() {
  local now sum=0 f t b
  now=$(date +%s)
  for f in "$D"/reserve.*; do
    [ -e "$f" ] || continue
    read -r t b <"$f" || continue
    if kill -0 "${f##*.}" 2>/dev/null && [ $((now - t)) -lt "$ramp" ]; then sum=$((sum + b)); else rm -f "$f"; fi
  done
  echo "$sum"
}
priority_waiting() {
  local f
  for f in "$D"/pwait.*; do
    [ -e "$f" ] || continue
    kill -0 "${f##*.}" 2>/dev/null && return 0
    rm -f "$f"
  done
  return 1
}

cap=$(ceiling)
[ "$need" -le "$cap" ] || { echo "heavy: HEAVY_MEM=$mem is over $slice's MemoryMax ($cap bytes)" >&2; exit 2; }
[ "$class" = priority ] && { : >"$D/pwait.$$"; trap 'rm -f "$D/pwait.$$"' EXIT; }

exec 8>"$D/queue-$class"
flock 8
said=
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
          [ -n "$said" ] || { echo 'heavy: waiting for the shared 120 s start gap' >&2; said=1; }
          break
        fi
      fi
      used=$(( $(current) + $(reserved) ))
      if [ $((used + need)) -gt "$cap" ]; then
        flock -u 7; exec 7>&-; flock -u 9; exec 9>&-
        [ -n "$said" ] || { echo "heavy: waiting for memory: $used used or reserved + $need > $cap in $slice" >&2; said=1; }
        break
      fi
      echo "$(date +%s) $need" >"$D/reserve.$$" || exit 2
      read -r tick _ </proc/uptime || exit 2
      printf '%s\n' "${tick/./}" >"$D/start.$$" && mv -fT "$D/start.$$" "$D/last-start-cs" || exit 2
      flock -u 7; exec 7>&-
      rm -f "$D/pwait.$$"
      flock -u 8; exec 8>&-
      systemd-run --user --quiet --slice="$slice" --scope "${max[@]}" --property=MemoryMax="$mem" --property=MemorySwapMax=0 $([ "$class" != priority ] && echo nice -n 10) "$@"
      rc=$?
      rm -f "$D/reserve.$$"
      exit $rc
    fi
    exec 9>&-
  done
  sleep 5 || exit $?
done
}
