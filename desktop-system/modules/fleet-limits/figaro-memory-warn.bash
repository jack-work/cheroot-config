set -u
cg=$1 warn=$2 high=$3 max=$4 notify=$5 every=${6:-5}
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

warned=
logged=
while :; do
  if used=$(working_set); then
    if [ "$used" -ge "$warn_bytes" ] && [ -z "$warned" ]; then
      text="figaro.service holds $(numfmt --to=iec "$used") outside reclaimable page cache (warning at $warn). At $high every aria is slowed; at $max the kernel kills its largest process, which is the daemon if no tool is larger. Largest now:
$(largest)
Move that work under heavy, or stop it."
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
