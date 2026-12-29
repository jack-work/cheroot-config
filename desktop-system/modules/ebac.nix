{ inputs, ... }:
let
  mkOperator =
    pkgs: ebac:
    let
      inherit (pkgs) lib;
      real = lib.getExe ebac;
      text = ''
        log_call() {
          local base
          if [[ -n ''${XDG_STATE_HOME:-} ]]; then
            base=$XDG_STATE_HOME
          elif [[ -n ''${HOME:-} ]]; then
            base=$HOME/.local/state
          else
            return 0
          fi
          local verb=$2 chain="" p=$PPID comm stat i
          [[ $verb =~ ^-{0,2}[a-z][a-z0-9-]{0,31}$ ]] || verb="?"
          for ((i = 0; i < 5; i++)); do
            [[ $p =~ ^[1-9][0-9]*$ ]] || break
            comm=$(<"/proc/$p/comm") || break
            chain+=''${chain:+<}''${comm//[[:cntrl:]<]/?}
            stat=$(<"/proc/$p/stat") || break
            read -r _ p _ <<<"''${stat##*) }"
          done
          local ts
          printf -v ts '%(%Y-%m-%dT%H:%M:%S%z)T' -1
          (
            umask 077
            { [[ -d $base/ebac ]] || ${pkgs.coreutils}/bin/mkdir -p "$base/ebac"; } &&
              printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$ts" "$1" "$$" "$PPID" "''${chain:--}" \
                "''${PWD//[[:cntrl:]]/?}" "$verb" "$3" >>"$base/ebac/caller.log"
          )
        }

        aria=''${FIGARO_ARIA:-}
        if [[ -z $aria ]]; then
          claim=-
        elif [[ $aria =~ ^[0-9a-f]{32}$ ]]; then
          claim=$aria
        else
          claim=invalid
        fi

        for arg in "$@"; do
          if [[ $arg =~ ^--?caller(=.*)?$ ]]; then
            log_call "$claim" "''${1:-}" refused-flag 2>/dev/null || true
            echo "ebac: --caller comes from FIGARO_ARIA only; refused" >&2
            exit 2
          fi
        done

        case $claim in
          -)
            log_call - "''${1:-}" pass 2>/dev/null || true
            exec ${real} "$@"
            ;;
          invalid)
            log_call invalid "''${1:-}" refused-aria 2>/dev/null || true
            echo "ebac: FIGARO_ARIA is not a 32-hex aria id; refused" >&2
            exit 2
            ;;
        esac
        log_call "$claim" "''${1:-}" pass 2>/dev/null || true
        exec ${real} --caller="$claim" "$@"
      '';
      script = pkgs.writeShellApplication {
        name = "ebac";
        inherit text;
      };
    in
    pkgs.symlinkJoin {
      name = "ebac-operator";
      paths = [ ebac ];
      postBuild = ''
        rm "$out/bin/ebac"
        ln -s ${lib.getExe script} "$out/bin/ebac"
      '';
      passthru = { inherit text; };
      meta.mainProgram = "ebac";
    };
  mkDiscloseGate =
    pkgs: ebac:
    pkgs.writeShellApplication {
      name = "ebacd-disclose-gate";
      runtimeInputs = [
        ebac
        pkgs.jq
      ];
      text = ''
        if [[ -n ''${EBAC_DISCLOSE_NAMES:-} ]]; then
          exit 0
        fi
        refuse() {
          echo "ebacd: refused to start: $*" >&2
          exit 1
        }
        roster=$(ebac ls --live -j) || refuse "cannot list the critics to check that none holds the GHE credential while EBAC_DISCLOSE_NAMES is unset"
        names=$(jq -r '(.critics // [])[] | select(.mode != "?") | .critic' <<<"$roster") || refuse "cannot read the critic list"
        held=()
        while IFS= read -r name; do
          [[ -n $name ]] || continue
          critic=$(ebac show --critic "$name" --live -j) || refuse "cannot read critic $name to check its forge credential"
          if jq -e '
            .critic
            | (.source // "") as $s
            | (if $s != "" then $s
               elif .mode == "teams" then "teams-chat"
               elif .mode == "author" then "github-author"
               elif .mode == "keel" then "keel-threads"
               else "github-pr" end) as $src
            | (.forge_cred // "") != "anonymous"
              and ($src | IN("keel-threads", "keel-branches", "aria-roster", "figaro-form", "github-releases", "goal-beat", "teams-chat", "teams-live") | not)
          ' <<<"$critic" >/dev/null; then
            held+=("$name")
          fi
        done <<<"$names"
        if ((''${#held[@]} > 0)); then
          refuse "''${held[*]} hold the GHE credential and EBAC_DISCLOSE_NAMES is unset: set the deployment's internal-names list or remove them"
        fi
      '';
    };
  mkTrustGuard =
    pkgs: pin:
    pkgs.writeShellApplication {
      name = "ebacd-trust-guard";
      runtimeInputs = [ pkgs.coreutils ];
      text = ''
        refuse() {
          echo "ebacd: refused to start: $*" >&2
          exit 1
        }
        file=''${XDG_CONFIG_HOME:-$HOME/.config}/ebac/config.json
        dir=$(dirname "$file")
        [[ -f $file && ! -L $file ]] || refuse "$file, ebac's trust root, is not a regular file"
        [[ -d $dir && ! -L $dir ]] || refuse "$dir is not a directory"
        me=$(id -u)
        [[ $(stat -c %u "$file") == "$me" ]] || refuse "$file is not owned by $(id -un)"
        [[ $(stat -c %u "$dir") == "$me" ]] || refuse "$dir is not owned by $(id -un)"
        [[ $(stat -c %a "$file") == 600 ]] || refuse "$file is mode $(stat -c %a "$file"), want 600"
        [[ $(stat -c %a "$dir") == 700 ]] || refuse "$dir is mode $(stat -c %a "$dir"), want 700"
        sum=$(sha256sum <"$file") || refuse "$file cannot be read"
        sum=''${sum%% *}
        if [[ $sum != ${pin} ]]; then
          refuse "$file has sha256 $sum, not the pinned ${pin}: any edit to the trust root needs a reviewed change to the pin"
        fi
      '';
    };
in
{
  perSystem =
    { pkgs, ... }:
    let
      stub = pkgs.symlinkJoin {
        name = "ebac-stub";
        paths = [
          (pkgs.writeShellScriptBin "ebac" ''
            printf '%s\0' "$@" > "$STUB_OUT"
            echo "$$" > "$STUB_OUT.pid"
          '')
          (pkgs.writeShellScriptBin "praxis" "exit 0")
        ];
        meta.mainProgram = "ebac";
      };
    in
    {
      checks.ebacd-disclose-gate =
        pkgs.runCommand "ebacd-disclose-gate"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            gate = mkDiscloseGate pkgs (
              pkgs.writeShellScriptBin "ebac" ''
                exec ${pkgs.python3}/bin/python3 ${../tests/ebacd-disclose-gate/stub.py} "$@"
              ''
            );
            fixtures = ../tests/ebacd-disclose-gate;
          }
          ''
            python3 "$fixtures/run.py" "$gate/bin/ebacd-disclose-gate" "$fixtures/cases.json"
            touch $out
          '';

      checks.ebacd-trust-guard =
        pkgs.runCommand "ebacd-trust-guard"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            guard = mkTrustGuard pkgs (builtins.fromJSON (builtins.readFile ../tests/ebacd-trust-guard/cases.json)).pin;
            fixtures = ../tests/ebacd-trust-guard;
          }
          ''
            python3 "$fixtures/run.py" "$guard/bin/ebacd-trust-guard" "$fixtures/cases.json"
            touch $out
          '';

      checks.ebac-operator =
        pkgs.runCommand "ebac-operator"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            operator = mkOperator pkgs stub;
            fixtures = ../tests/ebac-operator;
          }
          ''
            python3 "$fixtures/run.py" "$operator/bin/ebac" "$fixtures/cases.json"
            [ -x "$operator/bin/praxis" ]
            touch $out
          '';
    };

  flake.modules.homeManager.ebac =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.ebac;
    in
    {
      options.my.ebac = {
        package = lib.mkOption {
          type = lib.types.package;
          default = inputs.ebac.packages.${pkgs.stdenv.hostPlatform.system}.ebac;
        };
        discloseGate = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          default = mkDiscloseGate pkgs cfg.package;
          description = "ebacd's ExecStartPre: refuses to start while a critic holds the GHE credential and EBAC_DISCLOSE_NAMES is unset.";
        };
        operator = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          default = mkOperator pkgs cfg.package;
          description = "The ebac on PATH: passes FIGARO_ARIA as --caller and logs each call to $XDG_STATE_HOME/ebac/caller.log.";
        };
        daemon = {
          enable = lib.mkEnableOption "ebacd, the one scheduler for every critic's round";
          environment = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "ebacd's environment; its PATH must hold figaro and gh.";
          };
          trustedConfigSha256 = lib.mkOption {
            type = lib.types.nullOr (lib.types.strMatching "[0-9a-f]{64}");
            default = null;
            description = "The sha256 of the bytes of ~/.config/ebac/config.json, ebac's trust root when /etc/ebac is absent (`sha256sum`). Set, ebacd refuses to start unless the file is the user's, mode 600 in a 700 dir, and its bytes hash to this. Any edit, even whitespace or key order, needs a reviewed change to this pin.";
          };
        };
      };

      config = lib.mkMerge [
        { home.packages = [ cfg.operator ]; }
        (lib.mkIf cfg.daemon.enable {
          systemd.user.services.ebacd = {
            Unit = {
              Description = "ebacd: schedule every ebac critic's round under the shared budget";
              After = [ "network-online.target" ];
            };
            Service = {
              ExecStartPre =
                lib.optional (cfg.daemon.trustedConfigSha256 != null) (
                  lib.getExe (mkTrustGuard pkgs cfg.daemon.trustedConfigSha256)
                )
                ++ [ (lib.getExe cfg.discloseGate) ];
              ExecStart = "${lib.getExe cfg.package} daemon";
              Restart = "always";
              RestartSec = 10;
              Environment = [
                "NO_COLOR=1"
                "GH_PAGER="
              ]
              ++ lib.mapAttrsToList (name: value: "${name}=${value}") cfg.daemon.environment;
            };
            Install.WantedBy = [ "default.target" ];
          };
        })
      ];
    };
}
