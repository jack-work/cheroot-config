set -u
cg=$1 warn=$2 high=$3 max=$4 notify=$5 every=${6:-5}
export shm=${WARN_SHM_DIR:-/dev/shm} proc=${WARN_PROC_DIR:-/proc}
scan_sec=${WARN_SCAN_SEC:-5}
warn_bytes=$(numfmt --from=iec "$warn") || exit 2

working_set() {
  local current inactive
  { read -r current <"$cg/memory.current"; } 2>/dev/null || return 1
  inactive=$(awk '/^inactive_file /{print $2}' "$cg/memory.stat" 2>/dev/null)
  [ -n "$inactive" ] || return 1
  echo $((current - inactive))
}
largest() {
  local procs owner pid
  find "$cg" -name cgroup.procs 2>/dev/null | while read -r procs; do
    owner=${procs%/cgroup.procs}; owner=${owner##*/}
    while read -r pid; do
      awk -v pid="$pid" -v owner="$owner" '/^Name:/{n=$2} /^VmRSS:/{printf "%.1fG %s (pid %s, %s)\n", $2 / 1048576, n, pid, owner}' "/proc/$pid/status" 2>/dev/null
    done 2>/dev/null <"$procs"
  done | sort -rn | head -5
}
age() {
  local s=$(($(date +%s) - $1))
  if [ "$s" -lt 3600 ]; then echo "$((s / 60))m"; elif [ "$s" -lt 172800 ]; then echo "$((s / 3600))h"; else echo "$((s / 86400))d"; fi
}
unreadable() {
  local dir
  find "$proc"/[0-9]*/fd -maxdepth 0 ! -readable 2>/dev/null | while read -r dir; do
    awk -v uid="$UID" '/^Name:/{n=$2} /^Uid:/ && $2 == uid{print n}' "${dir%/fd}/status" 2>/dev/null
  done | sort
}
uses_of_shm() {
  find "$proc"/[0-9]*/fd "$proc"/[0-9]*/cwd -maxdepth 1 -lname "$shm/*" -printf '%p %l\n' 2>/dev/null
  grep -Hso " $shm/.*" "$proc"/[0-9]*/maps
}
holder() {
  local pid
  pid=$(entry=$1 awk '{
    e = ENVIRON["entry"]; target = substr($0, index($0, " ") + 1)
    if ((target == e || index(target, e "/") == 1) && match($1, /\/[0-9]+\/(fd|cwd|maps)/)) { split(substr($1, RSTART), part, "/"); print part[2]; exit }
  }')
  [ -n "$pid" ] && echo "$(cat "$proc/$pid/comm" 2>/dev/null) (pid $pid)"
}
largest_in_shm() {
  local uses blind size written entry owner held
  uses=$(uses_of_shm)
  blind=$(unreadable)
  find "$shm" -mindepth 1 -maxdepth 1 -print0 | du -xs0 -B1 --time --time-style=+%s --files0-from=- 2>/dev/null | sort -zrn | head -zn 5 |
    while IFS=$'\t' read -r -d '' size written entry; do
      owner=$(stat -c %U "$entry" 2>/dev/null) || continue
      held=$(holder "$entry" <<<"$uses") && held="held by $held" || held="no holder found"
      printf '%s %q (%s, last written %s ago): %s\n' "$(numfmt --to=iec "$size")" "$entry" "$owner" "$(age "$written")" "$held"
    done
  [ -z "$blind" ] || echo "No holder found is not proof: $(wc -l <<<"$blind") processes of $(id -un) could not be read: $(paste -sd ' ' <<<"$blind")"
}
export -f age unreadable uses_of_shm holder largest_in_shm
shared_memory() {
  local charged used list
  charged=$(awk '/^shmem /{print $2}' "$cg/memory.stat" 2>/dev/null)
  used=$(df -B1 --output=used "$shm" 2>/dev/null | tail -n 1)
  echo "$shm holds $(numfmt --to=iec "${used:-0}") on the whole box. figaro.service is charged $(numfmt --to=iec "${charged:-0}") of shared memory; files left there stay charged when their tool is gone, so killing tools does not free them."
  if ! list=$(timeout -k 1 "$scan_sec" "$BASH" -c largest_in_shm); then echo "Its entries could not be read within $scan_sec s."
  elif [ -z "$list" ]; then echo "It has no entries."
  else printf 'Largest entries:\n%s\n' "$list"; fi
}

warned=
logged=
while :; do
  if used=$(working_set); then
    if [ "$used" -ge "$warn_bytes" ] && [ -z "$warned" ]; then
      text="figaro.service holds $(numfmt --to=iec "$used") outside reclaimable page cache (warning at $warn). At $high every aria is slowed; at $max the kernel kills its largest process, which is the daemon if no tool is larger. Largest now:
$(largest)
Move that work under heavy, or stop it.
$(shared_memory)"
      answer=$(timeout 20 figaro send "$notify" -f -- "$text" 2>&1) && warned=1
      if [ -z "$logged" ]; then
        echo "$text"
        [ -n "$warned" ] || echo "not sent, trying again every $every s: $answer"
        logged=1
      elif [ -n "$warned" ]; then
        echo "sent now, after failed tries"
      fi
    elif [ "$used" -lt $((warn_bytes * 9 / 10)) ]; then
      warned=
      logged=
    fi
  fi
  sleep "$every" || exit
done
