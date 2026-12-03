{ ... }:
let
  hubVendor = "1a40";
  hubProduct = "0101";
  unitName = "merlin-kvm-recover.service";

  polkitRule = user: ''
    polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "${unitName}" &&
            action.lookup("verb") == "start" &&
            subject.user == "${user}") {
            return polkit.Result.YES;
        }
    });
  '';

  udevRule = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="${hubVendor}", ATTR{idProduct}=="${hubProduct}", ATTR{power/control}="on"
  '';

  mkRecover =
    {
      pkgs,
      user,
      niri,
      tools,
    }:
    pkgs.writeShellApplication {
      name = "merlin-kvm-recover";
      runtimeInputs = tools;
      text = ''
        user=${user}
        sys=''${MERLIN_KVM_SYS:-/sys}
        runtime=''${MERLIN_KVM_RUN:-/run/user}
        usb_devices=$sys/bus/usb/devices
        dry=
        tag=merlin-kvm-recover
        if [ "''${1:-}" = --dry-run ]; then
          dry=1
          tag="$tag dry-run"
        fi
        failed=0
        cycled=
        left=

        say() { echo "$tag: $*"; }

        put() {
          if [ -n "$dry" ]; then
            say "would write $1 to $2"
            return 0
          fi
          { printf '%s\n' "$1" > "$2"; } 2> /dev/null
        }

        pause() {
          if [ -z "$dry" ]; then
            sleep "$1"
          fi
        }

        trap 'for left in $cycled; do put 1 "$left/authorized" || true; done' EXIT

        find_cards() {
          local dp4 card
          for dp4 in "$sys"/class/drm/card*-DP-4; do
            card=''${dp4##*/}
            card=''${card%-DP-4}
            if [ -e "$dp4" ] && [ -e "$sys/class/drm/$card-DP-5" ]; then
              echo "$card"
            fi
          done
        }

        probe() {
          local cards card dir name good bad summary="" status=0
          cards=$(find_cards)
          if [ -z "$cards" ]; then
            say "probe: skipped, no DRM card has both DP-4 and DP-5"
            return 0
          fi
          for card in $cards; do
            good=
            bad=
            for dir in "$sys/class/drm/$card"-DP-*; do
              if [ ! -e "$dir/status" ]; then
                continue
              fi
              name=''${dir##*/}
              name=''${name#"$card"-}
              if put detect "$dir/status"; then
                good="$good $name"
              else
                bad="$bad $name"
              fi
            done
            if [ -n "$bad" ]; then
              status=1
              summary="$summary $card write failed on$bad (probed$good)"
            else
              summary="$summary $card$good"
            fi
          done
          if [ "$status" = 0 ]; then
            say "probe: ok,$summary"
          else
            say "probe: failed,$summary"
          fi
          return "$status"
        }

        find_hubs() {
          local dev vendor product bus
          for dev in "$usb_devices"/*; do
            if [ ! -f "$dev/idVendor" ] || [ ! -f "$dev/idProduct" ] || [ ! -f "$dev/busnum" ]; then
              continue
            fi
            read -r vendor < "$dev/idVendor"
            read -r product < "$dev/idProduct"
            read -r bus < "$dev/busnum"
            if [ "$vendor" = ${hubVendor} ] && [ "$product" = ${hubProduct} ]; then
              echo "''${dev##*/} $bus"
            fi
          done
        }

        sighted_buses() {
          local log line bus
          local -A seen=()
          if ! log=$(journalctl --dmesg --boot --no-pager --output cat \
            --grep 'New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct},' 2> /dev/null); then
            return 0
          fi
          while IFS= read -r line; do
            if [[ $line =~ ^usb\ ([0-9]+)-[0-9.]+:\ New\ USB\ device\ found,\ idVendor=${hubVendor},\ idProduct=${hubProduct}, ]]; then
              seen[''${BASH_REMATCH[1]}]=1
            fi
          done <<< "$log"
          for bus in "''${!seen[@]}"; do
            echo "$bus"
          done
        }

        usb() {
          local hubs name bus where what target hubnames="" status=0
          local buses=() targets=()
          local -A busset=()
          hubs=$(find_hubs)
          if [ -n "$hubs" ]; then
            where="hub"
            while read -r name bus; do
              busset[$bus]=1
              hubnames="$hubnames $name"
            done <<< "$hubs"
          else
            where="hub last seen on"
            for bus in $(sighted_buses); do
              busset[$bus]=1
            done
          fi
          buses=("''${!busset[@]}")
          if [ "''${#buses[@]}" = 0 ]; then
            say "usb: skipped, hub ${hubVendor}:${hubProduct} is absent and was not seen on any bus this boot"
            return 0
          fi
          if [ "''${#buses[@]}" != 1 ]; then
            say "usb: skipped, hub ${hubVendor}:${hubProduct} is on several buses (''${buses[*]})"
            return 0
          fi
          bus=''${buses[0]}
          if [ -n "$hubnames" ]; then
            for name in $hubnames; do
              targets+=("$usb_devices/$name")
            done
            where="hub$hubnames"
            what=''${hubnames# }
          else
            targets=("$usb_devices/usb$bus")
            where="hub last seen on usb$bus"
            what=usb$bus
          fi
          for target in "''${targets[@]}"; do
            if [ ! -e "$target/authorized" ]; then
              say "usb: skipped, ''${target##*/} has no authorized switch"
              return 0
            fi
          done

          cycled="''${targets[*]}"
          for target in "''${targets[@]}"; do
            put 0 "$target/authorized" || status=1
          done
          pause 1
          cycled=
          for target in "''${targets[@]}"; do
            if ! put 1 "$target/authorized" && ! { pause 1; put 1 "$target/authorized"; }; then
              cycled="$cycled $target"
              status=1
            fi
          done

          if [ "$status" != 0 ]; then
            say "usb: failed, $what authorized write refused ($where)"
            return 1
          fi
          if [ -n "$dry" ]; then
            say "usb: ok, $what would be cycled ($where)"
            return 0
          fi
          hubs=
          for _ in 1 2 3 4 5 6 7 8 9 10; do
            hubs=$(find_hubs)
            if [ -n "$hubs" ]; then
              break
            fi
            pause 0.5
          done
          if [ -n "$hubs" ]; then
            hubnames=
            while read -r name _; do
              hubnames="$hubnames $name"
            done <<< "$hubs"
            say "usb: ok, $what cycled, hub$hubnames back"
          else
            say "usb: ok, $what cycled, hub ${hubVendor}:${hubProduct} not back yet"
          fi
        }

        wake_monitors() {
          local uid dir candidate sock="" out rc=0
          if ! uid=$(id -u "$user" 2> /dev/null); then
            say "niri: failed, no user $user"
            return 1
          fi
          dir=$runtime/$uid
          for candidate in "$dir"/niri.*.sock; do
            if [ -S "$candidate" ] && { [ -z "$sock" ] || [ "$candidate" -nt "$sock" ]; }; then
              sock=$candidate
            fi
          done
          if [ -z "$sock" ]; then
            say "niri: skipped, no niri socket under $dir"
            return 0
          fi
          if [ -n "$dry" ]; then
            say "niri: ok, would run power-on-monitors as $user on $sock"
            return 0
          fi
          out=$(timeout 10 setpriv --reuid="$user" --regid="$user" --init-groups -- \
            env NIRI_SOCKET="$sock" ${pkgs.lib.escapeShellArg niri} msg action power-on-monitors 2>&1) || rc=$?
          if [ "$rc" = 124 ]; then
            say "niri: failed, no answer from $sock in 10 s"
            return 1
          fi
          if [ "$rc" != 0 ]; then
            say "niri: failed, status $rc on $sock: ''${out%%$'\n'*}"
            return 1
          fi
          say "niri: ok, power-on-monitors sent on $sock"
        }

        probe || failed=1
        usb || failed=1
        wake_monitors || failed=1
        exit "$failed"
      '';
    };

  realTools = pkgs: [
    pkgs.coreutils
    pkgs.util-linux
    pkgs.systemd
  ];
in
{
  flake.modules.nixos.merlin-kvm =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      user = config.my.workstation.user;
    in
    {
      systemd.services.merlin-kvm-recover = {
        description = "Re-probe DisplayPort, re-enumerate the KVM hub and wake the monitors";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe (mkRecover {
            inherit pkgs user;
            niri = lib.getExe config.programs.niri.package;
            tools = realTools pkgs;
          });
          TimeoutStartSec = "60s";
          NoNewPrivileges = true;
          PrivateTmp = true;
        };
      };
      security.polkit.extraConfig = polkitRule user;
      services.udev.extraRules = udevRule;
    };

  perSystem =
    { pkgs, ... }:
    let
      stubTools = pkgs.symlinkJoin {
        name = "merlin-kvm-recover-stub-tools";
        paths = [
          (pkgs.writeShellScriptBin "journalctl" ''
            [ "$*" = "--dmesg --boot --no-pager --output cat --grep New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}," ] || exit 64
            cat "$JOURNAL"
          '')
          (pkgs.writeShellScriptBin "id" ''
            echo 1000
          '')
          (pkgs.writeShellScriptBin "sleep" ''
            for f in "$MERLIN_KVM_SYS"/bus/usb/devices/*/authorized; do
              d=''${f%/authorized}
              echo "''${d##*/} $(cat "$f" 2> /dev/null)" >> "$SLEEPS"
            done
            if [ -n "''${TERM_ON_SLEEP:-}" ]; then
              kill -TERM "$PPID"
            fi
          '')
          (pkgs.writeShellScriptBin "setpriv" ''
            echo "$*" >> "$PRIVS"
            while [ "$1" != -- ]; do shift; done
            shift
            exec "$@"
          '')
          (pkgs.writeShellScriptBin "niri" ''
            echo "$NIRI_SOCKET $*" >> "$NIRIS"
            if [ -n "''${NIRI_HANG:-}" ]; then
              ${pkgs.coreutils}/bin/sleep 30
            fi
            exit "''${NIRI_STATUS:-0}"
          '')
        ];
      };
      recoverWithStubs = mkRecover {
        inherit pkgs;
        user = "gluck";
        niri = "${stubTools}/bin/niri";
        tools = [
          stubTools
          pkgs.coreutils
        ];
      };
      recoverForReal = mkRecover {
        inherit pkgs;
        user = "gluck";
        niri = "/run/current-system/sw/bin/niri";
        tools = realTools pkgs;
      };
      ruleHarness = pkgs.writeText "merlin-kvm-recover-rule.js" ''
        var rules = [];
        var polkit = {
          addRule: function (f) { rules.push(f); },
          addAdminRule: function (f) {},
          Result: { YES: "yes", NO: "no", AUTH_ADMIN: "auth_admin", AUTH_SELF: "auth_self" }
        };
        ${polkitRule "gluck"}
        function decide(id, details, user) {
          var action = { id: id, lookup: function (k) { return details[k]; } };
          var subject = { user: user };
          for (var i = 0; i < rules.length; i++) {
            var r = rules[i](action, subject);
            if (r !== undefined && r !== null) { return r; }
          }
          return "unhandled";
        }
        var manage = "org.freedesktop.systemd1.manage-units";
        var mine = "${unitName}";
        var cases = [
          ["yes", manage, { unit: mine, verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: mine, verb: "stop" }, "gluck"],
          ["unhandled", manage, { unit: mine, verb: "restart" }, "gluck"],
          ["unhandled", manage, { unit: mine, verb: "try-restart" }, "gluck"],
          ["unhandled", manage, { unit: mine, verb: "reload" }, "gluck"],
          ["unhandled", manage, { unit: mine }, "gluck"],
          ["unhandled", manage, { verb: "start" }, "gluck"],
          ["unhandled", manage, {}, "gluck"],
          ["unhandled", manage, { unit: "merlin-bootorder.service", verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: "merlin-kvm-recover", verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: mine + ".d", verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: "x" + mine, verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: "sshd.service", verb: "start" }, "gluck"],
          ["unhandled", manage, { unit: mine, verb: "start" }, "root"],
          ["unhandled", manage, { unit: mine, verb: "start" }, "nobody"],
          ["unhandled", manage, { unit: mine, verb: "start" }, "gluck2"],
          ["unhandled", "org.freedesktop.systemd1.manage-unit-files", { unit: mine, verb: "start" }, "gluck"],
          ["unhandled", "org.freedesktop.systemd1.reload-daemon", { unit: mine, verb: "start" }, "gluck"],
          ["unhandled", "org.freedesktop.login1.power-off", { unit: mine, verb: "start" }, "gluck"]
        ];
        var bad = 0;
        for (var i = 0; i < cases.length; i++) {
          var got = decide(cases[i][1], cases[i][2], cases[i][3]);
          if (got !== cases[i][0]) {
            print("case " + i + ": want " + cases[i][0] + " got " + got);
            bad++;
          }
        }
        if (rules.length !== 1) { print("want exactly one rule, got " + rules.length); bad++; }
        if (bad) { throw new Error("rule cases failed"); }
      '';
    in
    {
      checks.merlin-kvm-recover =
        pkgs.runCommand "merlin-kvm-recover"
          {
            nativeBuildInputs = [
              pkgs.duktape
              pkgs.python3Minimal
              pkgs.coreutils
              pkgs.diffutils
            ];
          }
          ''
            duk ${ruleHarness}

            actions=$(grep -o 'msg action [a-z-]*' ${recoverForReal}/bin/merlin-kvm-recover | sort -u)
            [ "$actions" = "msg action power-on-monitors" ]
            writes=$(grep -o "put [a-z0-9]* \"[^\"]*\"" ${recoverForReal}/bin/merlin-kvm-recover | sed 's/put [a-z0-9]* //' | sort -u)
            [ "$writes" = "$(printf '%s\n' '"$dir/status"' '"$left/authorized"' '"$target/authorized"')" ]

            export MERLIN_KVM_SYS=$PWD/sys MERLIN_KVM_RUN=$PWD/run
            export SLEEPS=$PWD/sleeps PRIVS=$PWD/privs NIRIS=$PWD/niris JOURNAL=$PWD/journal
            recover=${recoverWithStubs}/bin/merlin-kvm-recover

            usbdev() {
              mkdir -p "$MERLIN_KVM_SYS/bus/usb/devices/$1"
              echo "$2" > "$MERLIN_KVM_SYS/bus/usb/devices/$1/idVendor"
              echo "$3" > "$MERLIN_KVM_SYS/bus/usb/devices/$1/idProduct"
              echo "$4" > "$MERLIN_KVM_SYS/bus/usb/devices/$1/busnum"
              echo 1 > "$MERLIN_KVM_SYS/bus/usb/devices/$1/authorized"
            }
            world() {
              rm -rf sys run sleeps privs niris journal
              for n in 1 2 3 4 5; do
                mkdir -p "$MERLIN_KVM_SYS/class/drm/card1-DP-$n"
                echo connected > "$MERLIN_KVM_SYS/class/drm/card1-DP-$n/status"
              done
              mkdir -p "$MERLIN_KVM_SYS/class/drm/card1-HDMI-A-1" "$MERLIN_KVM_SYS/class/drm/card1-eDP-1"
              echo disconnected > "$MERLIN_KVM_SYS/class/drm/card1-HDMI-A-1/status"
              echo disconnected > "$MERLIN_KVM_SYS/class/drm/card1-eDP-1/status"
              for b in 1 3; do
                usbdev usb$b 1d6b 0002 $b
                echo 1 > "$MERLIN_KVM_SYS/bus/usb/devices/usb$b/authorized"
              done
              usbdev 3-1 ${hubVendor} ${hubProduct} 3
              usbdev 3-1.1 1235 8211 3
              usbdev 3-4 19f5 3247 3
              usbdev 1-7 05e3 0608 1
              mkdir -p "$MERLIN_KVM_RUN/1000"
              python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"
              : > journal
              : > sleeps
              : > privs
              : > niris
            }
            snapshot() {
              find "$MERLIN_KVM_SYS" -type f -exec sh -c 'for f; do echo "$f $(cat "$f")"; done' sh {} + | sort
            }
            run() {
              status=0
              got=$("$@") || status=$?
            }
            expect() {
              if [ "$got" != "$1" ]; then
                printf 'want:\n%s\ngot:\n%s\n' "$1" "$got" >&2
                exit 1
              fi
            }
            expect_status() {
              [ "$status" = "$1" ] || { echo "want status $1 got $status" >&2; exit 1; }
            }

            world
            run $recover
            expect_status 0
            expect "merlin-kvm-recover: probe: ok, card1 DP-1 DP-2 DP-3 DP-4 DP-5
            merlin-kvm-recover: usb: ok, 3-1 cycled, hub 3-1 back
            merlin-kvm-recover: niri: ok, power-on-monitors sent on $MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"
            for n in 1 2 3 4 5; do [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-DP-$n/status)" = detect ]; done
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-HDMI-A-1/status)" = disconnected ]
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-eDP-1/status)" = disconnected ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb1/authorized)" = 1 ]
            for d in 3-1 3-1.1 3-4 1-7; do [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/$d/authorized)" = 1 ]; done
            [ "$(grep ' 0$' sleeps)" = "3-1 0" ]
            [ "$(cat privs)" = "--reuid=gluck --regid=gluck --init-groups -- env NIRI_SOCKET=$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock ${stubTools}/bin/niri msg action power-on-monitors" ]
            [ "$(cat niris)" = "$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock msg action power-on-monitors" ]

            world
            for n in 1 2 3 4 5; do
              mv "$MERLIN_KVM_SYS/class/drm/card1-DP-$n" "$MERLIN_KVM_SYS/class/drm/card7-DP-$n"
            done
            mkdir -p "$MERLIN_KVM_SYS/class/drm/card1-DP-1" "$MERLIN_KVM_SYS/class/drm/card1-DP-4"
            echo connected > "$MERLIN_KVM_SYS/class/drm/card1-DP-1/status"
            echo connected > "$MERLIN_KVM_SYS/class/drm/card1-DP-4/status"
            run $recover
            expect_status 0
            case "$got" in "merlin-kvm-recover: probe: ok, card7 DP-1 DP-2 DP-3 DP-4 DP-5"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-DP-1/status)" = connected ]
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-DP-4/status)" = connected ]
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card7-DP-4/status)" = detect ]

            world
            rm -r "$MERLIN_KVM_SYS"/class/drm/card1-DP-*
            run $recover
            expect_status 0
            case "$got" in "merlin-kvm-recover: probe: skipped, no DRM card has both DP-4 and DP-5"*) ;; *) echo "$got" >&2; exit 1 ;; esac

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1"
            echo 'usb 3-1: New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}, bcdDevice= 1.11' > journal
            run $recover
            expect_status 0
            expect "merlin-kvm-recover: probe: ok, card1 DP-1 DP-2 DP-3 DP-4 DP-5
            merlin-kvm-recover: usb: ok, usb3 cycled, hub ${hubVendor}:${hubProduct} not back yet
            merlin-kvm-recover: niri: ok, power-on-monitors sent on $MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"
            [ "$(grep ' 0$' sleeps)" = "usb3 0" ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-4/authorized)" = 1 ]

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1"
            run $recover
            expect_status 0
            case "$got" in *"usb: skipped, hub ${hubVendor}:${hubProduct} is absent and was not seen on any bus this boot"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ ! -s sleeps ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1"
            usbdev usb2 1d6b 0002 2
            echo 1 > "$MERLIN_KVM_SYS/bus/usb/devices/usb2/authorized"
            printf '%s\n' \
              'usb 3-1: New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}, bcdDevice= 1.11' \
              'usb 2-3: New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}, bcdDevice= 1.11' > journal
            before=$(snapshot)
            run $recover
            expect_status 0
            case "$got" in *"usb: skipped, hub ${hubVendor}:${hubProduct} is on several buses (2 3)"*|*"usb: skipped, hub ${hubVendor}:${hubProduct} is on several buses (3 2)"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ ! -s sleeps ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb2/authorized)" = 1 ]

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1"
            echo 'usb 7-1: New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}, bcdDevice= 1.11' > journal
            run $recover
            expect_status 0
            case "$got" in *"usb: skipped, usb7 has no authorized switch"*) ;; *) echo "$got" >&2; exit 1 ;; esac

            world
            usbdev 1-3 ${hubVendor} ${hubProduct} 1
            run $recover
            expect_status 0
            case "$got" in *"usb: skipped, hub ${hubVendor}:${hubProduct} is on several buses"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ ! -s sleeps ]

            world
            rm -r "$MERLIN_KVM_SYS/class/drm/card1-DP-3/status"
            mkdir "$MERLIN_KVM_SYS/class/drm/card1-DP-3/status"
            NIRI_STATUS=3 run $recover
            expect_status 1
            expect "merlin-kvm-recover: probe: failed, card1 write failed on DP-3 (probed DP-1 DP-2 DP-4 DP-5)
            merlin-kvm-recover: usb: ok, 3-1 cycled, hub 3-1 back
            merlin-kvm-recover: niri: failed, status 3 on $MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock: "
            [ "$(cat $MERLIN_KVM_SYS/class/drm/card1-DP-5/status)" = detect ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]
            [ -s niris ]

            world
            NIRI_HANG=1 run $recover
            expect_status 1
            case "$got" in *"niri: failed, no answer from $MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock in 10 s") ;; *) echo "$got" >&2; exit 1 ;; esac

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized"
            mkdir "$MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized"
            run $recover
            expect_status 1
            case "$got" in *"usb: failed, 3-1 authorized write refused (hub 3-1)"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            case "$got" in *"niri: ok"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ "$(grep -c '^merlin-kvm-recover: ' <<< "$got")" = 3 ]

            world
            usbdev 3-2 ${hubVendor} ${hubProduct} 3
            run $recover
            expect_status 0
            case "$got" in *"usb: ok, 3-1 3-2 cycled, hub 3-1 3-2 back"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ "$(grep -c ' 0$' sleeps)" = 2 ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized)$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-2/authorized)" = 11 ]
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]

            world
            usbdev 3-2 ${hubVendor} ${hubProduct} 3
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-2/authorized"
            mkdir "$MERLIN_KVM_SYS/bus/usb/devices/3-2/authorized"
            run $recover
            expect_status 1
            case "$got" in *"usb: failed, 3-1 3-2 authorized write refused (hub 3-1 3-2)"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized)" = 1 ]

            world
            rm "$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"
            touch "$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"
            run $recover
            expect_status 0
            case "$got" in *"niri: skipped, no niri socket under $MERLIN_KVM_RUN/1000"*) ;; *) echo "$got" >&2; exit 1 ;; esac
            [ ! -s niris ]

            world
            for pid in 1000 2000; do
              python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$MERLIN_KVM_RUN/1000/niri.wayland-1.$pid.sock"
              touch -d '1 hour ago' "$MERLIN_KVM_RUN/1000/niri.wayland-1.$pid.sock"
            done
            run $recover
            expect_status 0
            [ "$(cut -d' ' -f1 niris)" = "$MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock" ]

            world
            TERM_ON_SLEEP=1 run $recover
            expect_status 143
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized)" = 1 ]
            [ "$(grep ' 0$' sleeps)" = "3-1 0" ]
            [ ! -s niris ]

            world
            usbdev 3-2 ${hubVendor} ${hubProduct} 3
            TERM_ON_SLEEP=1 run $recover
            expect_status 143
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized)$(cat $MERLIN_KVM_SYS/bus/usb/devices/3-2/authorized)" = 11 ]
            [ "$(grep -c ' 0$' sleeps)" = 2 ]

            world
            rm -r "$MERLIN_KVM_SYS/bus/usb/devices/3-1"
            echo 'usb 3-1: New USB device found, idVendor=${hubVendor}, idProduct=${hubProduct}, bcdDevice= 1.11' > journal
            TERM_ON_SLEEP=1 run $recover
            expect_status 143
            [ "$(cat $MERLIN_KVM_SYS/bus/usb/devices/usb3/authorized)" = 1 ]
            [ "$(grep ' 0$' sleeps)" = "usb3 0" ]

            world
            before=$(snapshot)
            run $recover --dry-run
            expect_status 0
            [ "$(snapshot)" = "$before" ]
            [ ! -s sleeps ]
            [ ! -s privs ]
            [ ! -s niris ]
            expect "merlin-kvm-recover dry-run: would write detect to $MERLIN_KVM_SYS/class/drm/card1-DP-1/status
            merlin-kvm-recover dry-run: would write detect to $MERLIN_KVM_SYS/class/drm/card1-DP-2/status
            merlin-kvm-recover dry-run: would write detect to $MERLIN_KVM_SYS/class/drm/card1-DP-3/status
            merlin-kvm-recover dry-run: would write detect to $MERLIN_KVM_SYS/class/drm/card1-DP-4/status
            merlin-kvm-recover dry-run: would write detect to $MERLIN_KVM_SYS/class/drm/card1-DP-5/status
            merlin-kvm-recover dry-run: probe: ok, card1 DP-1 DP-2 DP-3 DP-4 DP-5
            merlin-kvm-recover dry-run: would write 0 to $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized
            merlin-kvm-recover dry-run: would write 1 to $MERLIN_KVM_SYS/bus/usb/devices/3-1/authorized
            merlin-kvm-recover dry-run: usb: ok, 3-1 would be cycled (hub 3-1)
            merlin-kvm-recover dry-run: niri: ok, would run power-on-monitors as gluck on $MERLIN_KVM_RUN/1000/niri.wayland-1.1944.sock"

            touch $out
          '';
    };
}
