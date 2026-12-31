{
  flake.modules.homeManager.spain-alarm-watch =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.spainAlarmWatch;
    in
    {
      options.my.spainAlarmWatch = {
        king = lib.mkOption {
          type = lib.types.str;
          description = "The role that hears first when Spain's alarm cannot speak or cannot be read.";
        };
        second = lib.mkOption {
          type = lib.types.str;
          description = "The role that hears it an hour later if it still lasts.";
        };
        mender = lib.mkOption {
          type = lib.types.str;
          description = "The role that hears each alarm Spain has for Gluck, sent to him or not, and its end, and each deploy of Spain that went red, and the next green one.";
        };
      };

      config = {
        systemd.user.services.spain-alarm-watch = {
          Unit.Description = "Tell the king when Spain's alarm cannot speak";
          Service = {
            Type = "oneshot";
            ExecStart = "${pkgs.python3}/bin/python ${./spain-alarm-watch/spain_alarm_watch.py} ${cfg.king} ${cfg.second} ${cfg.mender}";
            Environment = [
              "FIGARO_NO_SELF_SPAWN=1"
              "PATH=${
                lib.makeBinPath [
                  pkgs.openssh
                  config.programs.figaro.package
                ]
              }"
            ];
            StateDirectory = "spain-alarm-watch";
            TimeoutStartSec = "4m";
            UMask = "0077";
          };
        };

        systemd.user.timers.spain-alarm-watch = {
          Unit.Description = "Look at Spain's alarm and deploys every minute";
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
      checks.spain-alarm-watch = pkgs.runCommand "spain-alarm-watch" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${../tests/spain-alarm-watch.py} ${./spain-alarm-watch} ${../tests/spain-alarm-watch.json} > $out || { cat $out; exit 1; }
      '';
    };
}
