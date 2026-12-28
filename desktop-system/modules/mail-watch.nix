{ inputs, ... }:
{
  flake.modules.homeManager.mail-watch =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      mailWatch = pkgs.writeShellApplication {
        name = "mail-watch";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.jq
          inputs.gws.packages.${pkgs.stdenv.hostPlatform.system}.default
          config.programs.figaro.package
        ];
        bashOptions = [
          "nounset"
          "pipefail"
        ];
        text = builtins.readFile ./mail-watch/mail-watch.bash;
      };
    in
    {
      systemd.user.services.mail-watch = {
        Unit.Description = "tell a role about new Gmail to or from the addresses in ~/.config/mail-watch";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe mailWatch;
          Environment = [ "FIGARO_NO_SELF_SPAWN=1" ];
          TimeoutStartSec = "5m";
          UMask = "0077";
        };
      };

      systemd.user.timers.mail-watch = {
        Unit.Description = "mail-watch, every 15 minutes";
        Timer = {
          OnCalendar = "*:0/15";
          RandomizedDelaySec = "1m";
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };

  perSystem =
    { pkgs, ... }:
    {
      checks.mail-watch =
        pkgs.runCommand "mail-watch"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.jq
            ];
          }
          ''
            bash ${../tests/mail-watch.sh} ${./mail-watch/mail-watch.bash} > $out || { cat $out; exit 1; }
          '';
    };
}
