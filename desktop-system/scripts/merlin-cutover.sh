#!/usr/bin/env bash
set -euo pipefail

desktop=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
state=${MERLIN_CUTOVER_STATE:-$HOME/.local/state/merlin-cutover}
mnt=${MERLIN_MNT:-/mnt}
mapper=merlin
merlin_address=100.92.208.109
spain_builder=100.103.40.20
sor_client=100.110.114.109
install_tools=$HOME/.local/state/merlin-backup/install-tools
backup_keys=$HOME/.local/state/merlin-backup

fleet_services=(
  figla-fermata.service telefono.service figscope.service keel-tasks.service keel-door.service
  figaro-forms-bridge.service figaro-forms-bridge-tunnel.service
  figaro-approvals.service figaro-approvals-tunnel.service
  figaro-door-tunnel.service figaro-web-serve.service ebacd.service ebacd-dev-share.service
)
dropped_units=(ghrev.timer figla-catchup-d147a226.timer hush-agent.socket ebac-queue.timer ebac-reconcile.timer)
fixed_excludes=(/.cache /go/pkg /.npm /.local/share/containers /.nix-profile /.local/state/nix /.local/state/home-manager)
merlin_fleet=(
  figaro.socket figaro.service figaro-door-tunnel.service
  figaro-forms-bridge.service figaro-forms-bridge-tunnel.service keel-tasks.service keel-sync.timer
  telefono.service figla-fermata.service figla-catchup.timer ebacd.service
  figaro-approvals.service figaro-approvals-tunnel.service figaro-queue-watch.timer
  home-backup.timer home-backup-prune.timer
)
copied_figaro_files=(config.toml credo.md policy.toml keys.toml outfits/default/default.toml outfits/landing.toml)

failures=0
ok() { printf 'ok    %s\n' "$*"; }
bad() {
  printf 'FAIL  %s\n' "$*"
  failures=$((failures + 1))
}
note() { printf '      %s\n' "$*"; }
heading() { printf '\n== %s\n' "$*"; }
as_root() {
  printf '\nType as root, in order:\n\n'
  printf '  %s\n' "$@"
  printf '\n'
}
finish() {
  if [ "$failures" -gt 0 ]; then
    printf '\n%d check(s) failed.\n' "$failures"
    exit 1
  fi
  printf '\nAll checks passed.\n'
}

on_host() {
  if [ "$(uname -n)" != "$1" ]; then
    echo "this phase runs on $1, not $(uname -n)" >&2
    exit 2
  fi
}

merlin_attr() { nix eval --raw "$desktop#nixosConfigurations.merlin.config.$1" 2>/dev/null; }

merlin_toplevel() {
  if [ "$(uname -n)" = merlin ]; then
    readlink -f /run/current-system
  else
    nix build --no-link --print-out-paths "$desktop#nixosConfigurations.merlin.config.system.build.toplevel" 2>/dev/null
  fi
}

home_generation_of() {
  grep -o '/nix/store/[a-z0-9]*-home-manager-generation' "$1/etc/systemd/system/home-manager-gluck.service" | head -n1
}

home_files_of() { readlink -f "$(home_generation_of "$1")/home-files"; }

declared_paths() { find "$1" \( -type f -o -type l \) -printf '/%P\n' | sort; }

figaro_clients() { pgrep -u "$USER" -x figaro -a || true; }

each_unit() {
  local verb=$1 unit
  shift
  while IFS= read -r unit; do
    [ -n "$unit" ] || continue
    systemctl --user "$verb" "$unit" 2>/dev/null || true
  done
}

spent_figla_timers() {
  local unit next
  for unit in $(systemctl --user list-unit-files 'figla-*.timer' --state=enabled --no-legend | awk '{print $1}'); do
    case "$unit" in figla-catchup*.timer) continue ;; esac
    next=$(systemctl --user show -P NextElapseUSecRealtime "$unit")
    if [ -z "$next" ] || [ "$next" = 0 ]; then
      printf '%s\n' "$unit"
    fi
  done
}

phase_preflight() {
  on_host gluck
  local toplevel gen hf mine theirs path
  heading "repo and system"
  note "checkout $(git -C "$desktop" rev-parse --short HEAD) ($(git -C "$desktop" rev-parse --abbrev-ref HEAD))"
  if toplevel=$(merlin_toplevel) && [ -n "$toplevel" ]; then ok "Merlin toplevel $toplevel"; else
    bad "cannot build nixosConfigurations.merlin from $desktop"
    finish
  fi
  gen=$(home_generation_of "$toplevel")
  hf=$(home_files_of "$toplevel")
  note "Merlin home generation $gen"

  heading "figaro release"
  mine=$(figaro --version | awk 'NR == 1 {gsub(/[(,]/, "", $3); print $2, $3}')
  theirs=$("$gen/home-path/bin/figaro" --version | awk 'NR == 1 {gsub(/[(,]/, "", $3); print $2, $3}')
  if [ "$mine" = "$theirs" ]; then ok "gluck and Merlin both run figaro $mine"; else bad "gluck runs $mine, Merlin $theirs"; fi
  if figaro keys -j >/dev/null 2>&1; then ok "figaro keys -j accepts keys.toml"; else bad "figaro keys -j refuses keys.toml"; fi

  heading "~/.config/figaro against Merlin's Home Manager"
  for path in "${copied_figaro_files[@]}"; do
    if [ -f "$HOME/.config/figaro/$path" ] && [ ! -L "$HOME/.config/figaro/$path" ]; then ok "copied with the home: $path"; else bad "not a plain file on gluck: ~/.config/figaro/$path"; fi
  done
  while IFS= read -r path; do
    if [ -e "$hf$path" ] || [ -L "$hf$path" ]; then ok "declared on Merlin: ~$path"; else bad "gluck's Home Manager owns ~$path; Merlin does not declare it"; fi
  done < <(find "$HOME/.config/figaro" -lname '/nix/store/*-home-manager-files/*' -printf '/.config/figaro/%P\n' | sort)
  while IFS= read -r path; do
    if [ -L "$HOME$path" ]; then
      case "$(readlink "$HOME$path")" in
        /nix/store/*) continue ;;
      esac
    fi
    if [ -e "$HOME$path" ] || [ -L "$HOME$path" ]; then note "kept on gluck (Merlin declares it): ~$path"; fi
  done < <(declared_paths "$hf")

  heading "units the run sheet names"
  local unit
  for unit in "${fleet_services[@]}" "${dropped_units[@]}" figaro-queue-watch.timer keel-sync.timer figla-catchup.timer; do
    printf '      %-36s %s\n' "$unit" "$(systemctl --user show -P ActiveState "$unit")/$(systemctl --user show -P UnitFileState "$unit")"
  done
  note "spent figla timers (disabled at stop): $(spent_figla_timers | wc -l)"

  heading "tools, devices, keys"
  for unit in rsync zstd age tar sha256sum efibootmgr cryptsetup; do
    if command -v "$unit" >/dev/null; then ok "$unit"; else bad "$unit not on PATH"; fi
  done
  if [ -x "$install_tools/bin/nixos-install" ]; then ok "nixos-install at $install_tools/bin"; else bad "no nixos-install at $install_tools/bin"; fi
  for path in "$(merlin_attr 'boot.initrd.luks.devices.merlin.device')" "$(merlin_attr 'fileSystems."/boot".device')"; do
    if [ -e "$path" ]; then ok "device $path"; else bad "device $path missing"; fi
  done
  if findmnt "$mnt" >/dev/null; then bad "$mnt is already a mount point"; else ok "$mnt is free"; fi
  for path in recipient.txt identity.txt; do
    if [ -s "$backup_keys/$path" ]; then ok "$backup_keys/$path present"; else bad "$backup_keys/$path missing"; fi
  done
  note "identity.txt must be in 1Password before stop (run sheet step 0)"
  if ssh -o BatchMode=yes -o ConnectTimeout=10 spain true 2>/dev/null; then ok "ssh spain"; else bad "ssh spain fails"; fi
  if efibootmgr 2>/dev/null | grep -q '^Boot0000\* Merlin'; then ok "Boot0000 is Merlin"; else bad "Boot0000 is not Merlin"; fi
  finish
}

phase_stop() {
  on_host gluck
  mkdir -p "$state"
  local spent ebac_timers
  if [ ! -s "$state/schema-gluck.txt" ]; then
    figaro doctor schema >"$state/schema-gluck.txt"
    figaro list -H -a >"$state/list-gluck.txt"
  fi
  ok "schema recorded in $state/schema-gluck.txt"
  mapfile -t spent < <(spent_figla_timers)
  mapfile -t ebac_timers < <(systemctl --user list-units 'ebac@*.timer' --all --no-legend --plain | awk '{print $1}')
  systemctl --user stop '*.timer'
  printf '%s\n' "${fleet_services[@]}" | each_unit stop
  printf '%s\n' "${dropped_units[@]}" "${ebac_timers[@]}" "${spent[@]}" | sed '/^$/d' >"$state/disabled-at-stop.txt"
  each_unit disable <"$state/disabled-at-stop.txt"
  ok "timers and fleet stopped; $(wc -l <"$state/disabled-at-stop.txt") dropped units disabled"
  figaro stop || true
  if [ -n "$(figaro_clients)" ]; then
    bad "figaro processes remain; close these panes, then run stop again:"
    figaro_clients | sed 's/^/      /'
  else
    ok "no figaro process left"
  fi
  finish
}

phase_store_copy() {
  on_host gluck
  if [ -n "$(figaro_clients)" ]; then
    bad "figaro is running; run stop first"
    finish
  fi
  local d r sum remote count
  d=/srv/archive/gluck/merlin-cutover-$(date +%Y%m%d)
  r=$(cat "$backup_keys/recipient.txt")
  ssh spain "mkdir -p $d"
  tar -C "$HOME" -cf - --numeric-owner --xattrs --acls .local/state/figaro .config/figaro |
    zstd -T0 -3 -q | age -r "$r" | tee >(sha256sum | cut -d' ' -f1 >"$state/store.sha") |
    ssh spain "cat > $d/figaro-store.tar.zst.age.part && mv $d/figaro-store.tar.zst.age.part $d/figaro-store.tar.zst.age"
  wait $!
  sum=$(cat "$state/store.sha")
  remote=$(ssh spain "sha256sum $d/figaro-store.tar.zst.age" | cut -d' ' -f1)
  if [ "$sum" = "$remote" ]; then ok "spain holds $d/figaro-store.tar.zst.age, sha256 $sum"; else bad "sha256 differs: local $sum, spain $remote"; fi
  count=$(ssh spain "cat $d/figaro-store.tar.zst.age" | age -d -i "$backup_keys/identity.txt" | zstd -dcq | tar -t | wc -l)
  if [ "$count" -gt 0 ]; then ok "the copy decrypts and lists $count entries"; else bad "the copy lists nothing"; fi
  finish
}

phase_excludes() {
  on_host gluck
  mkdir -p "$state"
  local toplevel hf
  toplevel=$(merlin_toplevel)
  hf=$(home_files_of "$toplevel")
  declared_paths "$hf" >"$state/merlin-declared.txt"
  find "$HOME" -xdev \( -path "$HOME/.cache" -o -path "$HOME/go/pkg" -o -path "$HOME/.npm" -o -path "$HOME/.local/share/containers" \) -prune \
    -o -lname '/nix/store/*' -printf '/%P\n' 2>/dev/null | sort >"$state/gluck-store-links.txt" || true
  find "$HOME" -xdev \( -path "$HOME/.cache" -o -path "$HOME/go/pkg" -o -path "$HOME/.npm" -o -path "$HOME/.local/share/containers" \) -prune \
    -o -lname '/nix/store/*-home-manager-files/*' -printf '/%P\n' 2>/dev/null | sort >"$state/gluck-hm-links.txt" || true
  { printf '%s\n' "${fixed_excludes[@]}"; cat "$state/gluck-store-links.txt" "$state/merlin-declared.txt"; } | sort -u >"$state/excludes.txt"
  ok "$state/excludes.txt: $(wc -l <"$state/excludes.txt") paths stay off the copy ($(wc -l <"$state/merlin-declared.txt") Merlin declares)"
  if grep -n '[][*?]' "$state/excludes.txt" | sed 's/^/      wildcard in an excluded path: /' | grep .; then
    bad "rsync reads these as patterns; check each one by hand"
  fi
  heading "gluck Home Manager links Merlin does not declare"
  local path
  while IFS= read -r path; do
    case "$path" in
      /.config/figaro/*) bad "~$path" ;;
      *) note "~$path" ;;
    esac
  done < <(comm -23 "$state/gluck-hm-links.txt" "$state/merlin-declared.txt")
  finish
}

phase_root_copy() {
  on_host gluck
  if [ ! -s "$state/excludes.txt" ]; then
    echo "run excludes first" >&2
    exit 2
  fi
  if [ -n "$(figaro_clients)" ]; then
    echo "figaro is running; run stop first" >&2
    exit 2
  fi
  local toplevel luks esp h=$mnt/home/gluck
  toplevel=$(merlin_toplevel)
  luks=$(merlin_attr 'boot.initrd.luks.devices.merlin.device')
  esp=$(merlin_attr 'fileSystems."/boot".device')
  printf 'Merlin toplevel to install: %s\n' "$toplevel"
  as_root \
    "sudo systemctl stop tailscaled" \
    "sudo cryptsetup open $luks $mapper" \
    "sudo mount -o subvol=@,compress=zstd,noatime /dev/mapper/$mapper $mnt" \
    "sudo mount -o subvol=@home,compress=zstd,noatime /dev/mapper/$mapper $mnt/home" \
    "sudo mount -o subvol=@nix,compress=zstd,noatime /dev/mapper/$mapper $mnt/nix" \
    "sudo mount -o subvol=@log,compress=zstd,noatime /dev/mapper/$mapper $mnt/var/log" \
    "sudo mount -o fmask=0077,dmask=0077 $esp $mnt/boot" \
    "[ ! -e $h/.local/state/figaro ] || sudo mv -T $h/.local/state/figaro $h/.local/state/figaro.trial" \
    "[ ! -e $h/.config/figaro ] || sudo mv -T $h/.config/figaro $h/.config/figaro.trial" \
    "[ ! -e $mnt/var/lib/tailscale ] || sudo mv -T $mnt/var/lib/tailscale $mnt/var/lib/tailscale.trial" \
    "sudo rsync -aHAX --numeric-ids --info=progress2 --exclude-from=$state/excludes.txt $HOME/ $h/"
  printf 'Then, as gluck: %s verify-copy\n' "$0"
  as_root \
    "sudo cp -a /var/lib/tailscale $mnt/var/lib/tailscale" \
    "sudo cp -a /etc/ssh/ssh_host_* $mnt/etc/ssh/" \
    "sudo env PATH=\"\$PATH\" $install_tools/bin/nixos-install --system $toplevel --root $mnt --no-root-passwd --no-channel-copy" \
    "sudo readlink $mnt/nix/var/nix/profiles/system"
  printf 'The last line must print %s.\n' "$toplevel"
  printf 'If the bootloader step fails on the chroot PATH:\n'
  printf '  sudo %s/bin/nixos-enter --root %s -c "NIXOS_INSTALL_BOOTLOADER=1 /nix/var/nix/profiles/system/bin/switch-to-configuration boot"\n' "$install_tools" "$mnt"
  printf 'Then, as gluck: %s retire-gluck\n' "$0"
}

phase_verify_copy() {
  on_host gluck
  local h=$mnt/home/gluck out
  if [ ! -d "$h/.local/state/figaro" ]; then
    bad "$h/.local/state/figaro is missing; is Merlin mounted and copied?"
    finish
  fi
  out=$(rsync -aHAX --numeric-ids --checksum --dry-run --itemize-changes --delete \
    --exclude-from="$state/excludes.txt" \
    --include=/.config/ --include='/.config/figaro/***' \
    --include=/.local/ --include=/.local/state/ --include='/.local/state/figaro/***' \
    --exclude='*' "$HOME/" "$h/" 2>&1 | grep -Ev '^\.d\S* (\./|\.config/|\.local/|\.local/state/)$') || true
  if [ -z "$out" ]; then
    ok "~/.config/figaro and ~/.local/state/figaro equal on Merlin, byte for byte"
    date -Is >"$state/copy-verified"
  else
    bad "the copy differs:"
    printf '%s\n' "$out" | head -n 40 | sed 's/^/      /'
  fi
  for path in "${copied_figaro_files[@]}"; do
    if [ -f "$h/.config/figaro/$path" ]; then ok "on Merlin: ~/.config/figaro/$path"; else bad "missing on Merlin: ~/.config/figaro/$path"; fi
  done
  finish
}

phase_retire_gluck() {
  on_host gluck
  if [ ! -e "$state/copy-verified" ]; then
    echo "run verify-copy first: retiring gluck before the copy is verified would strand the store" >&2
    exit 2
  fi
  systemctl --user list-unit-files --type=timer --state=enabled --no-legend | awk '{print $1}' >"$state/disabled-at-retire.txt"
  printf '%s\n' "${fleet_services[@]}" >>"$state/disabled-at-retire.txt"
  each_unit disable <"$state/disabled-at-retire.txt"
  ok "timers and fleet units disabled on gluck (list in $state/disabled-at-retire.txt)"
  if [ -d "$HOME/.local/state/figaro" ]; then
    mv -T "$HOME/.local/state/figaro" "$HOME/.local/state/figaro.on-merlin"
  fi
  ok "gluck's store is now ~/.local/state/figaro.on-merlin"
  as_root \
    "sudo systemctl disable --now tailscaled" \
    "sudo mv -T /var/lib/tailscale /var/lib/tailscale.on-merlin" \
    "sudo install -d -m 0700 /etc/ssh/on-merlin" \
    "sudo mv /etc/ssh/ssh_host_* /etc/ssh/on-merlin/" \
    "sudo umount -R $mnt" \
    "sudo cryptsetup close $mapper" \
    "sudo efibootmgr --bootnext 0000" \
    "sudo systemctl reboot"
  printf 'On Merlin, after login: %s merlin-up\n' "$desktop/scripts/merlin-cutover.sh"
  finish
}

phase_merlin_up() {
  on_host merlin
  local toplevel hf path links=0 strays=0 owned=0 schema line
  toplevel=$(merlin_toplevel)
  hf=$(home_files_of "$toplevel")
  heading "system and home"
  note "running $toplevel"
  if [ "$(systemctl show -P Result home-manager-gluck.service)" = success ]; then ok "home-manager-gluck succeeded"; else bad "home-manager-gluck did not succeed"; fi
  while IFS= read -r path; do
    owned=$((owned + 1))
    if [ -L "$HOME$path" ] && [[ "$(readlink "$HOME$path")" == /nix/store/*-home-manager-files/* ]]; then links=$((links + 1)); fi
    if [ -e "$HOME$path.from-gluck" ] || [ -L "$HOME$path.from-gluck" ]; then
      strays=$((strays + 1))
      bad "moved aside: ~$path.from-gluck"
    fi
  done < <(declared_paths "$hf")
  if [ "$links" = "$owned" ]; then ok "all $owned declared files are Home Manager links"; else bad "$((owned - links)) of $owned declared files are not Home Manager links"; fi
  if [ "$strays" = 0 ]; then ok "no .from-gluck file"; fi
  for path in "${copied_figaro_files[@]}"; do
    if [ -f "$HOME/.config/figaro/$path" ]; then ok "~/.config/figaro/$path"; else bad "missing ~/.config/figaro/$path"; fi
  done
  line=$(find "$HOME/.config/figaro/outfits" -maxdepth 1 -name 'role-*.toml' -lname '/nix/store/*' 2>/dev/null | wc -l) || line=0
  if [ "$line" -gt 0 ] && [ -L "$HOME/.config/figaro/roles.json" ]; then ok "$line role outfits and roles.json from kingdom"; else bad "no role outfits or roles.json: is Merlin on the flip?"; fi

  heading "K3: the builder's sshd"
  if grep -qx 'AllowUsers nixremote' /etc/ssh/sshd_config && grep -qx 'PasswordAuthentication no' /etc/ssh/sshd_config &&
    grep -qx 'KbdInteractiveAuthentication no' /etc/ssh/sshd_config && grep -qx 'PermitRootLogin no' /etc/ssh/sshd_config; then
    ok "sshd: nixremote only, keys only, no root"
  else bad "sshd_config is not keys-only for nixremote alone"; fi
  if [ "$(grep -c . /etc/ssh/authorized_keys.d/nixremote 2>/dev/null)" = 1 ] &&
    grep -q "^restrict,from=\"$spain_builder\",command=\"[^\"]*nix-daemon --stdio\" ssh-ed25519 " /etc/ssh/authorized_keys.d/nixremote; then
    ok "nixremote admits spain's key alone, as nix-daemon --stdio from $spain_builder"
  else bad "nixremote's authorized key is not spain's restricted key alone"; fi
  if [ "$(systemctl show -P ActiveState sshd.service)" = active ]; then ok "sshd active"; else bad "sshd not active"; fi
  if getent passwd nixremote >/dev/null; then ok "user nixremote"; else bad "no user nixremote"; fi
  listening=$(ss -Hltn 2>/dev/null | awk '{print $4}')
  if [ "$(printf '%s\n' "$listening" | grep -E ':(22|2222|2223)$' | sort -u)" = "$(printf '%s\n' "$merlin_address:2222" "$merlin_address:2223")" ]; then
    ok "sshd listens on $merlin_address:2222 and :2223 alone, nothing in the kernel on 22"
  else bad "sshd is not alone on $merlin_address:2222 and :2223: $(printf '%s\n' "$listening" | grep -E ':(22|2222|2223)$' | sort -u | paste -sd' ')"; fi
  if [ "$(grep -c . /etc/ssh/authorized_keys.d/gluck 2>/dev/null)" = 1 ] &&
    grep -q "^from=\"$sor_client\" ssh-ed25519 " /etc/ssh/authorized_keys.d/gluck; then
    ok "gluck admits one key on 2223, from $sor_client"
  else bad "gluck's authorized key is not one key restricted to $sor_client"; fi

  heading "K4: approvals"
  line=$(systemctl --user cat figaro-approvals.service 2>/dev/null) || line=
  if grep -q -- '--admin admin' <<<"$line" && grep -q -- '--listen 127.0.0.1:7482' <<<"$line" &&
    grep -q '^LoadCredential=edge:' <<<"$line" && ! grep '^ExecStart=' <<<"$line" | grep -q edge; then
    ok "figaro-approvals: --admin admin, 127.0.0.1:7482, edge secret through LoadCredential"
  else bad "figaro-approvals unit is not as K4 reads"; fi
  if ss -Htln 'sport = :7482' | awk '{print $4}' | grep -qv '^127\.0\.0\.1:'; then bad "something listens on :7482 beyond 127.0.0.1"; else ok ":7482 bound to 127.0.0.1 only (or not yet)"; fi

  heading "figaro"
  note "figaro doctor unit: $(figaro doctor unit 2>&1 | head -n1)"
  if [ -s "$state/schema-gluck.txt" ]; then
    schema=$(figaro doctor schema 2>&1) || true
    if [ "$schema" = "$(cat "$state/schema-gluck.txt")" ]; then ok "figaro doctor schema equals gluck's"; else
      bad "figaro doctor schema differs from gluck's:"
      diff <(cat "$state/schema-gluck.txt") <(printf '%s\n' "$schema") | sed 's/^/      /' || true
    fi
  else bad "no $state/schema-gluck.txt from gluck"; fi
  note "arias listed: gluck $(grep -c . "$state/list-gluck.txt" 2>/dev/null || echo '?'), Merlin $(figaro list -H -a 2>/dev/null | grep -c .)"
  if command -v figaro-apply >/dev/null; then
    note "figaro-apply --check:"
    figaro-apply --check 2>&1 | tail -n 5 | sed 's/^/      /' || bad "figaro-apply --check failed"
  else bad "no figaro-apply: Merlin is not the apply host"; fi

  heading "tailnet"
  if tailscale ip -4 2>/dev/null | grep -qx "$merlin_address"; then ok "tailscale answers as $merlin_address"; else bad "tailscale is not $merlin_address"; fi
  line=$(tailscale debug prefs 2>/dev/null) || line=
  case "$line" in
    "") note "cannot read tailscale prefs; check by hand that Tailscale SSH is on" ;;
    *'"RunSSH": true'*) ok "Tailscale SSH on" ;;
    *) bad "Tailscale SSH is off: tailscaled-set has not run, or failed" ;;
  esac

  heading "fleet units"
  local unit active
  for unit in "${merlin_fleet[@]}"; do
    active=$(systemctl --user show -P ActiveState "$unit")
    case "$active" in
      active) ok "$unit" ;;
      *) note "$unit is $active; start with: systemctl --user start $unit" ;;
    esac
  done
  as_root \
    "sudo journalctl -b -u home-manager-gluck | grep 'will be moved'" \
    "sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|allowusers) '" \
    "sudo iptables -S nixos-fw | grep -- '--dport 22'"
  printf 'Expect: no line from journalctl; sshd -T says no, no, no, nixremote; two iptables rules, -i tailscale0 -s %s --dport 2222 and -s %s --dport 2223.\n' "$spain_builder" "$sor_client"
  printf 'Then: unlock hush; %s fleet-up\n' "$0"
  finish
}

phase_fleet_up() {
  on_host merlin
  local unit
  printf '%s\n' "${merlin_fleet[@]}" | each_unit start
  for unit in "${merlin_fleet[@]}"; do
    if [ "$(systemctl --user show -P ActiveState "$unit")" = active ]; then ok "$unit"; else bad "$unit: $(systemctl --user show -P ActiveState "$unit")"; fi
  done
  if figla catchup >/dev/null 2>&1; then ok "figla catchup"; else bad "figla catchup failed"; fi
  note "ebacd, last lines:"
  journalctl --user -u ebacd -n 5 --no-pager 2>/dev/null | sed 's/^/      /' || true
  if command -v ebac >/dev/null && ebac ls >/dev/null 2>&1; then ok "ebac ls"; else bad "ebac ls failed"; fi
  if hush doctor 2>/dev/null | grep -q restic-gluck; then ok "hush knows restic-gluck"; else bad "hush doctor lists no restic-gluck"; fi
  printf '\nBy hand, when the fleet is settled:\n'
  printf '  %s\n' \
    "curl -sI https://fig.kelliher.info | head -n1" \
    "open https://approvals.kelliher.info (behind Authelia; lists the King's form)" \
    "hush restic-gluck snapshots" \
    "systemctl --user start home-backup.service && hush restic-gluck snapshots --host merlin" \
    "hush restic-gluck key add" \
    "nix profile install github:googleworkspace/cli nixpkgs#rclone nixpkgs#google-cloud-sdk"
  printf 'key add: a second repo password, kept in 1Password. nix profile: the tools gluck had outside Home Manager (gws for the gmail skill).\n'
  finish
}

phase_rollback_gluck() {
  on_host gluck
  if [ -d "$HOME/.local/state/figaro.on-merlin" ] && [ ! -e "$HOME/.local/state/figaro" ]; then
    mv -T "$HOME/.local/state/figaro.on-merlin" "$HOME/.local/state/figaro"
    ok "store back at ~/.local/state/figaro"
  fi
  cat "$state/disabled-at-retire.txt" "$state/disabled-at-stop.txt" 2>/dev/null | sort -u | each_unit enable
  printf '%s\n' timers.target "${fleet_services[@]}" | each_unit start
  ok "re-enabled what stop and retire-gluck disabled; fleet started"
  as_root \
    "[ ! -e /var/lib/tailscale.on-merlin ] || sudo mv -T /var/lib/tailscale.on-merlin /var/lib/tailscale" \
    "[ ! -d /etc/ssh/on-merlin ] || sudo sh -c 'mv /etc/ssh/on-merlin/ssh_host_* /etc/ssh/ && rmdir /etc/ssh/on-merlin'" \
    "sudo systemctl enable --now tailscaled"
  printf 'If Merlin renewed the node key, gluck needs sudo tailscale up once.\n'
  printf 'Only while Merlin is down: one machine holds %s at a time.\n' "$merlin_address"
  finish
}

usage() {
  cat <<EOF
usage: $(basename "$0") <phase>

On gluck, in order:
  preflight      read-only checks: release, figaro config against Merlin's Home Manager, units, devices
  stop           4a: record the schema, stop timers and the fleet, disable dropped units, figaro stop
  store-copy     4b: the cold store copy to spain, checked and decrypted
  excludes       4c: write the exclude list (store links and every path Merlin's Home Manager declares)
  root-copy      4c, 4d and the install: prints the root commands
  verify-copy    4c: the figaro config and store on Merlin equal gluck's
  retire-gluck   5 and 5a: disable gluck's fleet, set its store aside, print the root commands and the reboot
  rollback-gluck undo 5, 5a and 4a on gluck (Merlin down)

On Merlin, after login:
  merlin-up      6, K3, K4, 7, 8: home, sshd, approvals, figaro, tailnet, fleet units
  fleet-up       7: start the fleet units, figla catchup, ebac, hush

Never runs sudo. State: $state
EOF
}

case "${1:-}" in
  preflight) phase_preflight ;;
  stop) phase_stop ;;
  store-copy) phase_store_copy ;;
  excludes) phase_excludes ;;
  root-copy) phase_root_copy ;;
  verify-copy) phase_verify_copy ;;
  retire-gluck) phase_retire_gluck ;;
  rollback-gluck) phase_rollback_gluck ;;
  merlin-up) phase_merlin_up ;;
  fleet-up) phase_fleet_up ;;
  *)
    usage
    exit 2
    ;;
esac
