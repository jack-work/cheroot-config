{ ... }:
let
  loaderPath = pkgs: "\\EFI\\systemd\\systemd-boot${pkgs.stdenv.hostPlatform.efiArch}.efi";

  mkPlan =
    pkgs:
    let
      program = pkgs.writeText "merlin-bootorder-plan.awk" ''
        /^Boot[0-9A-Fa-f]{4}[* ]/ {
            line = tolower($0)
            if (index(line, ",gpt," ENVIRON["PARTUUID"] ",") > 0 && index(line, ENVIRON["LOADER"]) > 0) {
                id = toupper(substr($1, 5, 4))
                matching[id] = 1
                if (firstMatch == "") firstMatch = id
            }
            next
        }

        /^BootOrder:/ {
            sub(/^BootOrder:[ \t]*/, "")
            count = split(toupper($0), order, ",")
            haveOrder = 1
        }

        END {
            if (firstMatch == "") exit 2
            if (!haveOrder) exit 1
            position = 0
            for (i = 1; i <= count; i++) {
                if (order[i] in matching) { position = i; break }
            }
            if (position == 1) exit 0
            chosen = position ? order[position] : firstMatch
            result = chosen
            for (i = 1; i <= count; i++) {
                if (i != position) result = result "," order[i]
            }
            print result
        }
      '';
    in
    pkgs.writeShellApplication {
      name = "merlin-bootorder-plan";
      runtimeInputs = [ pkgs.gawk ];
      text = ''
        PARTUUID=''${1,,} LOADER=''${2,,} exec gawk -f ${program}
      '';
    };

  mkReorder =
    {
      pkgs,
      esp,
      efibootmgr,
      findmnt,
    }:
    pkgs.writeShellApplication {
      name = "merlin-bootorder";
      runtimeInputs = [
        efibootmgr
        findmnt
        pkgs.gnused
        (mkPlan pkgs)
      ];
      text = ''
        say() { echo "merlin-bootorder: $*"; }

        partuuid=$(findmnt --noheadings --output PARTUUID --target ${pkgs.lib.escapeShellArg esp}) || partuuid=
        if [ -z "$partuuid" ]; then
          say "${esp} has no partition GUID, BootOrder left alone"
          exit 0
        fi

        if ! entries=$(efibootmgr --verbose); then
          say "efibootmgr cannot read the firmware entries, BootOrder left alone"
          exit 1
        fi

        status=0
        wanted=$(printf '%s\n' "$entries" | merlin-bootorder-plan "$partuuid" ${pkgs.lib.escapeShellArg (loaderPath pkgs)}) || status=$?
        case $status in
          0) ;;
          2)
            say "no systemd-boot entry on partition $partuuid in the firmware, BootOrder left alone"
            exit 0
            ;;
          *)
            say "efibootmgr listed no BootOrder, left alone"
            exit 1
            ;;
        esac

        if [ -z "$wanted" ]; then
          exit 0
        fi

        current=$(printf '%s\n' "$entries" | sed -n 's/^BootOrder: //p')
        efibootmgr --bootorder "$wanted" > /dev/null
        say "BootOrder $current -> $wanted"
      '';
    };

  espPartuuid = "e7e9f9ca-40b3-46a9-b38f-2d31fdb31240";
in
{
  flake.modules.nixos.merlin-bootorder =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      esp = config.boot.loader.efi.efiSysMountPoint;
    in
    {
      config = lib.mkIf config.boot.loader.systemd-boot.enable {
        systemd.services.merlin-bootorder = {
          description = "Keep systemd-boot first in the UEFI BootOrder";
          wantedBy = [ "multi-user.target" ];
          unitConfig = {
            ConditionPathIsMountPoint = "/sys/firmware/efi/efivars";
            RequiresMountsFor = esp;
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe (mkReorder {
              inherit pkgs esp;
              efibootmgr = pkgs.efibootmgr;
              findmnt = pkgs.util-linux;
            });
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectHome = true;
          };
        };
      };
    };

  perSystem =
    { pkgs, ... }:
    let
      stubTools = pkgs.symlinkJoin {
        name = "merlin-bootorder-stub-tools";
        paths = [
          (pkgs.writeShellScriptBin "efibootmgr" ''
            case "$1" in
              --verbose) cat "$FIXTURE" ;;
              --bootorder) printf '%s\n' "$2" >> "$WRITES" ;;
              *) echo "unexpected efibootmgr $*" >&2; exit 64 ;;
            esac
          '')
          (pkgs.writeShellScriptBin "findmnt" ''
            echo ${espPartuuid}
          '')
        ];
      };
      reorderWithStubs = mkReorder {
        inherit pkgs;
        esp = "/boot";
        efibootmgr = stubTools;
        findmnt = stubTools;
      };
      reorderForReal = mkReorder {
        inherit pkgs;
        esp = "/boot";
        efibootmgr = pkgs.efibootmgr;
        findmnt = pkgs.util-linux;
      };
    in
    {
      checks.merlin-bootorder =
        pkgs.runCommand "merlin-bootorder"
          {
            nativeBuildInputs = [ (mkPlan pkgs) ];
            fixtures = ../tests/merlin-bootorder;
            loader = loaderPath pkgs;
          }
          ''
            plan() {
              merlin-bootorder-plan ${espPartuuid} "$loader" < "$fixtures/$1.txt"
            }

            expect() {
              local fixture=$1 wantOut=$2 wantStatus=$3 gotOut gotStatus=0
              gotOut=$(plan "$fixture") || gotStatus=$?
              if [ "$gotStatus" != "$wantStatus" ] || [ "$gotOut" != "$wantOut" ]; then
                echo "$fixture: want status $wantStatus and '$wantOut', got status $gotStatus and '$gotOut'" >&2
                exit 1
              fi
            }

            expect today 0000,0007,0008,0009,0001,0002 0
            expect already-right "" 0
            expect not-in-order 0000,0007,0008,0009,0001,0002 0
            expect file-form 0000,0009,0007,0008,0001,0002 0
            expect missing "" 2
            expect other-esp "" 2

            status=0
            printf 'Boot0000* Merlin\tHD(3,GPT,${espPartuuid},0x1,0x2)/\\EFI\\SYSTEMD\\SYSTEMD-BOOTX64.EFI\n' \
              | merlin-bootorder-plan ${espPartuuid} "$loader" || status=$?
            [ "$status" = 1 ]

            export WRITES=$PWD/writes
            run() {
              rm -f "$WRITES"
              FIXTURE=$fixtures/$1.txt ${reorderWithStubs}/bin/merlin-bootorder
            }

            got=$(run today)
            [ "$got" = "merlin-bootorder: BootOrder 0007,0008,0009,0000,0001,0002 -> 0000,0007,0008,0009,0001,0002" ]
            [ "$(cat "$WRITES")" = 0000,0007,0008,0009,0001,0002 ]

            got=$(run already-right)
            [ -z "$got" ]
            [ ! -e "$WRITES" ]

            got=$(run missing)
            [ "$got" = "merlin-bootorder: no systemd-boot entry on partition ${espPartuuid} in the firmware, BootOrder left alone" ]
            [ ! -e "$WRITES" ]

            calls=$(grep -o 'efibootmgr --[a-z]*' ${reorderForReal}/bin/merlin-bootorder | sort -u)
            [ "$calls" = "$(printf 'efibootmgr --bootorder\nefibootmgr --verbose')" ]

            touch $out
          '';
    };
}
