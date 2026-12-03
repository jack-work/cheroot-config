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

  espPartuuid = "e7e9f9ca-40b3-46a9-b38f-2d31fdb31240";
in
{
  perSystem =
    { pkgs, ... }:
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

            touch $out
          '';
    };
}
