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
          if [[ $arg == --caller || $arg == --caller=* ]]; then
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
