let
  mkReader = pkgs: pkgs.writers.writePython3Bin "notify-reader" { } (builtins.readFile ./notify-reader.py);
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.notify-reader =
        pkgs.runCommand "notify-reader"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            program = mkReader pkgs;
            fixtures = ../../tests/notify-reader;
          }
          ''
            python3 "$fixtures/run.py" "$program/bin/notify-reader"
            touch $out
          '';
    };

  flake.modules.homeManager.notify-reader =
    hm@{ lib, pkgs, ... }:
    let
      cfg = hm.config.my.notifyReader;
    in
    {
      options.my.notifyReader = {
        august = lib.mkOption {
          type = lib.types.str;
          description = "The august program that lists the issues.";
        };
        figaro = lib.mkOption {
          type = lib.types.str;
          default = lib.getExe hm.config.my.figaro.package;
          defaultText = lib.literalExpression "lib.getExe config.my.figaro.package";
          description = "The figaro program that reads a long text from its form.";
        };
        person = lib.mkOption {
          type = lib.types.str;
          description = "Whose questions, and whose words that got an answer.";
        };
        host = lib.mkOption {
          type = lib.types.str;
          example = "edge-host";
          description = "ssh destination where the sender listens.";
        };
        socket = lib.mkOption {
          type = lib.types.strMatching "/run/[a-z0-9/-]+\\.sock";
          default = "/run/notify/in.sock";
          description = "The sender's socket on that host.";
        };
      };

      config.systemd.user.services.notify-reader = {
        Unit = {
          Description = "What waits for ${cfg.person} in August, handed to the sender of notifications on ${cfg.host}";
          After = [ "figaro.service" ];
          StartLimitIntervalSec = 0;
        };
        Service = {
          ExecStart = lib.getExe (mkReader pkgs);
          Environment = [
            "FIGARO_NO_SELF_SPAWN=1"
            "NOTIFY_READER_AUGUST=${cfg.august}"
            "NOTIFY_READER_FIGARO=${cfg.figaro}"
            "NOTIFY_READER_PERSON=${cfg.person}"
            "\"NOTIFY_READER_HAND=${
              lib.escape [ "\"" "\\" ] (
                builtins.toJSON [
                  (lib.getExe pkgs.openssh)
                  "-o"
                  "BatchMode=yes"
                  "-o"
                  "ConnectTimeout=10"
                  cfg.host
                  "curl -sS --fail --max-time 20 --unix-socket ${cfg.socket} -H 'Content-Type: application/json' --data-binary @- http://notify/"
                ]
              )
            }\""
          ];
          Restart = "always";
          RestartSec = 10;
          UMask = "0077";
          NoNewPrivileges = true;
          LockPersonality = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
