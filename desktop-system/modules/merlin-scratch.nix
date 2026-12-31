{ ... }:
let
  mkCommand =
    pkgs: user:
    pkgs.writeShellApplication {
      name = "merlin-530";
      excludeShellChecks = [ "SC2016" ];
      runtimeInputs = with pkgs; [
        btrfs-progs
        coreutils
        cryptsetup
        diffutils
        gawk
        getent
        gnugrep
        procps
        psmisc
        systemd
        util-linux
      ];
      text = ''
        serial=2330E86498DC
        partuuid=8d7776ed-5a6a-4b6a-9610-8f534c35ac3d
        sectors=1111490560
        luks_uuid=5e530a11-4d65-4b1e-9530-6d65726c696e
        map=merlin-scratch
        mapper=/dev/mapper/$map
        keydir=/var/lib/merlin-530
        key=$keydir/key
        top=/scratch
        builds=/nix/var/nix/builds
        user=${user}

        say() { echo "merlin-530: $*"; }
        stop() {
          say "STOPPED: $*" >&2
          exit 1
        }

        find_partition() {
          local link=/dev/disk/by-partuuid/$partuuid sys disk found
          udevadm settle -t 30 || true
          [ -b "$link" ] || stop "there is no partition with the id $partuuid. Nothing was written."
          found=$(lsblk -nro PARTUUID | grep -cx "$partuuid" || true)
          [ "$found" = 1 ] || stop "$found partitions carry the id $partuuid. Nothing was written."
          part=$(realpath "$link")
          sys=$(realpath "/sys/class/block/''${part##*/}")
          disk=$(dirname "$sys")
          [ "$(cat "$sys/partition" 2>/dev/null)" = 2 ] || stop "$part is not partition 2. Nothing was written."
          [ "$(tr -d ' \n' < "$disk/device/serial" 2>/dev/null)" = "$serial" ] || stop "$part is not on the disk with the serial number $serial. Nothing was written."
          [ "$(cat "$sys/size")" = "$sectors" ] || stop "$part has $(cat "$sys/size") sectors, expected $sectors. Nothing was written."
          majmin=$(cat "$sys/dev")
          holders=$sys/holders
        }

        is_open() { [ -b "$mapper" ]; }

        open_is_ours() {
          local dm
          dm=$(realpath "$mapper")
          [ -e "$holders/''${dm##*/}" ]
        }

        prove_unused() {
          local used held entry name
          used=$(awk -v m="$majmin" '$3 == m { print $5 }' /proc/self/mountinfo)
          [ -z "$used" ] || stop "$part is mounted at $used. Nothing was written."
          if awk 'NR > 1 { print $1 }' /proc/swaps | grep -qx "$part"; then
            stop "$part is in use as swap. Nothing was written."
          fi
          for entry in /sys/fs/btrfs/*/devices/"''${part##*/}"; do
            [ ! -e "$entry" ] || stop "$part belongs to a mounted btrfs. Nothing was written."
          done
          for held in "$holders"/*; do
            [ -e "$held" ] || continue
            name=$(cat "$held/dm/name" 2>/dev/null || true)
            [ "$name" = "$map" ] || stop "$part is held by ''${name:-''${held##*/}}. Nothing was written."
          done
          if is_open && ! open_is_ours; then
            stop "$mapper is open on another disk. Nothing was written."
          fi
          for entry in "$part" "$partuuid" "$(blkid -p -s UUID -o value "$part" || true)"; do
            [ -n "$entry" ] || continue
            if grep -v '^#' /etc/crypttab /etc/fstab 2>/dev/null | grep -qF "$entry"; then
              stop "/etc/crypttab or /etc/fstab names $entry. Nothing was written."
            fi
          done
        }

        key_opens() {
          [ -s "$key" ] && cryptsetup open --test-passphrase --key-file "$key" "$part" 2>/dev/null
        }

        look() {
          local out rc=0 kind id at spot filled=0
          out=$(blkid -p -o export "$part") || rc=$?
          [ "$rc" = 0 ] || [ "$rc" = 2 ] || stop "I cannot tell what is on $part (blkid says $rc). Nothing was written."
          out=$(grep -vE '^(DEVNAME=|PART_ENTRY_)' <<< "$out" | grep . || true)
          if [ -z "$out" ]; then
            for at in 67108928 274877907008; do
              if [ "$(dd if="$part" bs=1 skip="$at" count=8 status=none | tr -d '\0')" = _BHRfS_M ]; then
                say "no header at the front, but a leftover of an old btrfs further in"
              fi
            done
            for spot in $(seq 0 63); do
              if ! cmp -s -n 1048576 -i $((spot * 8000 * 1048576)):0 "$part" /dev/zero; then
                filled=$((filled + 1))
              fi
            done
            say "$part, 530 GB: no header and no file system on it. I read 64 spots: $((64 - filled)) are zeros, $filled hold old bytes that nothing refers to."
            found=empty
            return
          fi
          kind=$(sed -n 's/^\(PT\)\?TYPE=//p' <<< "$out" | head -n 1)
          id=$(sed -n 's/^UUID=//p' <<< "$out")
          if [ "$kind" != crypto_LUKS ] || [ "$id" != "$luks_uuid" ]; then
            stop "$part is not empty: it holds ''${kind:-something} ''${id:-without an id}. Nothing was written."
          fi
          if key_opens; then
            say "$part is set up already, its key fits"
            found=ours
          else
            say "$part was set up by this command, but its key is gone or does not fit. What is on it cannot be read any more."
            is_open && stop "it is open now. Run: merlin-530 remove. Nothing was written."
            found=locked
          fi
        }

        consent() {
          local word=
          say "$1"
          printf 'Type %s to go on, anything else stops: ' "$2"
          read -r word || true
          echo
          [ "$word" = "$2" ] || stop "you did not type $2. Nothing was written."
        }

        step_key() {
          [ ! -s "$key" ] || return 0
          install -d -m 0700 "$keydir"
          (umask 377 && rm -f "$key.new" && head -c 64 /dev/urandom > "$key.new")
          sync "$key.new"
          mv "$key.new" "$key"
          sync "$keydir"
          say "key file made: $key"
        }

        step_luks() {
          [ "$found" != ours ] || return 0
          cryptsetup luksFormat --batch-mode --type luks2 --uuid "$luks_uuid" --label "$map" \
            --pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-file "$key" "$part"
          say "encryption made"
        }

        step_open() {
          is_open && return 0
          cryptsetup open --allow-discards --key-file "$key" "$part" "$map"
          udevadm settle -t 20 || true
          say "unlocked"
        }

        step_filesystem() {
          local kind rc=0
          kind=$(blkid -p -s TYPE -o value "$mapper") || rc=$?
          [ "$rc:$kind" != 0:btrfs ] || return 0
          [ "$rc" = 2 ] || stop "inside the encryption is ''${kind:-something unknown}, not btrfs. I leave it alone."
          say "making the file system, up to a minute, Merlin may be slow meanwhile"
          mkfs.btrfs -q -f -L "$map" "$mapper"
          say "file system made"
        }

        folders() {
          install -d -m 0755 "$top/nix-builds"
          install -d -m 1777 "$top/tmp"
          install -d -m 0755 -o "$user" -g "$(id -gn "$user")" "$top/go-build"
        }

        step_mount() {
          if [ "$(findmnt -nro SOURCE --mountpoint "$top" || true)" = "$mapper" ]; then
            return 0
          fi
          ! mountpoint -q "$top" || stop "something else is mounted at $top"
          install -d -m 0755 "$top"
          folders
          mount -t btrfs -o noatime,nosuid,nodev,compress=zstd:1 "$mapper" "$top"
          say "mounted at $top"
        }

        step_folders() { folders; }

        step_nix() {
          [ -d "$builds" ] || return 0
          ! mountpoint -q "$builds" || return 0
          if pgrep -G nixbld > /dev/null; then
            say "nix builds are running, so their folder moves later: at the next restart, or when you run merlin-530 again"
            return 0
          fi
          mount --bind "$top/nix-builds" "$builds"
          say "nix builds go to $top now"
        }

        step_go() {
          local cache
          cache=$(getent passwd "$user" | cut -d: -f6)/.cache/go-build
          runuser -u "$user" -- test -d "$cache" -a ! -L "$cache" || return 0
          if pgrep -x 'go|gopls|compile|link|staticcheck' > /dev/null; then
            say "go is running, so its cache moves later: at the next restart, or when you run merlin-530 again"
            return 0
          fi
          runuser -u "$user" -- sh -c '[ ! -e "$1.old" ] && mv "$1" "$1.old" && ln -sT "$2" "$1"' sh "$cache" "$top/go-build" \
            || { say "go's cache stays where it is ($cache.old is in the way)"; return 0; }
          say "go's cache goes to $top now, the old one is $cache.old and can be deleted"
        }

        bring_up() {
          step_open
          step_filesystem
          step_mount
          step_folders
          step_nix
          step_go
        }

        setup() {
          find_partition
          prove_unused
          look
          case $found in
            empty) consent "I will encrypt $part and put a new file system on it. The rest of the disk is not touched." format ;;
            locked) consent "I will start afresh on $part. Its old content is lost for good." format ;;
          esac
          step_key
          step_luks
          bring_up
          df -h "$top"
          say "DONE. It comes up by itself after a restart once the new base is switched in."
        }

        boot() {
          find_partition
          prove_unused
          if ! key_opens; then
            stop "the key does not open $part. Merlin runs without $top. Run: merlin-530"
          fi
          step_open
          [ "$(blkid -p -s TYPE -o value "$mapper" || true)" = btrfs ] || stop "no file system on $part yet. Run: merlin-530"
          step_mount
          step_folders
          step_nix
          step_go
        }

        remove() {
          local cache
          find_partition
          prove_unused
          [ "$(blkid -p -s UUID -o value "$part" || true)" = "$luks_uuid" ] || stop "$part was not set up by this command. Nothing was written."
          consent "Everything under $top will be lost, and $part is empty again." remove
          ! mountpoint -q "$builds" || umount "$builds" || stop "a nix build uses $builds. Wait for it, then run this again."
          if mountpoint -q "$top" && ! umount "$top"; then
            fuser -vm "$top" || true
            stop "these programs use $top. End them, then run this again."
          fi
          ! is_open || cryptsetup close "$map"
          cache=$(getent passwd "$user" | cut -d: -f6)/.cache/go-build
          runuser -u "$user" -- sh -c '[ ! -L "$1" ] || { rm "$1"; if [ -d "$1.old" ]; then mv "$1.old" "$1"; else mkdir "$1"; fi; }' sh "$cache"
          cryptsetup erase --batch-mode "$part"
          wipefs -q -a "$part"
          dd if=/dev/zero of="$part" bs=1M count=32 conv=fsync status=none
          rm -rf "$keydir"
          say "DONE. $part is empty, everything is as before."
        }

        if [ "$(id -u)" != 0 ]; then
          exec /run/wrappers/bin/sudo -- "$(realpath "$0")" "$@"
        fi
        exec 9> /run/merlin-530.lock
        flock -n 9 || stop "merlin-530 runs already"
        case ''${1:-setup} in
          setup) setup ;;
          boot) boot ;;
          remove) remove ;;
          *) stop "use: merlin-530, or merlin-530 remove" ;;
        esac
      '';
    };
in
{
  flake.modules.nixos.merlin-scratch =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      command = mkCommand pkgs config.my.merlinScratch.user;
    in
    {
      options.my.merlinScratch.user = lib.mkOption { type = lib.types.str; };

      config = {
        environment.systemPackages = [ command ];
        systemd.services.merlin-530 = {
          description = "Merlin's second partition at /scratch";
          wantedBy = [ "multi-user.target" ];
          unitConfig.ConditionPathExists = "/var/lib/merlin-530/key";
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${lib.getExe command} boot";
            TimeoutStartSec = 120;
          };
        };
      };
    };
}
