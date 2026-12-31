{
  flake.modules.homeManager.deploy-grant-ring =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.deployGrantRing;
    in
    {
      options.my.deployGrantRing = {
        august = lib.mkOption {
          type = lib.types.package;
          description = "The august that asks.";
        };
        owner = lib.mkOption {
          type = lib.types.str;
          description = "The role that answers for the question.";
        };
      };

      config = {
        systemd.user.services.deploy-grant-ring = {
          Unit.Description = "Ask Gluck in August when the right to change Spain ends";
          Service = {
            Type = "oneshot";
            ExecStart = "${pkgs.python3}/bin/python ${./deploy-grant-ring/deploy_grant_ring.py} ${lib.escapeShellArg cfg.owner}";
            Environment = [
              "FIGARO_NO_SELF_SPAWN=1"
              "PATH=${
                lib.makeBinPath [
                  pkgs.openssh
                  cfg.august
                  config.programs.figaro.package
                ]
              }"
            ];
            StateDirectory = "deploy-grant-ring";
            TimeoutStartSec = "4m";
            UMask = "0077";
          };
        };

        systemd.user.timers.deploy-grant-ring = {
          Unit.Description = "Look at Spain's deploy grant every minute";
          Timer = {
            OnStartupSec = "5m";
            OnUnitActiveSec = "1m";
            AccuracySec = "5s";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };

  perSystem =
    { pkgs, ... }:
    {
      checks.deploy-grant-ring = pkgs.runCommand "deploy-grant-ring" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../tests/deploy-grant-ring.py} ${./deploy-grant-ring} > $out || { cat $out; exit 1; }
      '';
    };
}
