let
  mkOrderAnswer = pkgs: pkgs.writers.writePython3Bin "order-answer" { } (builtins.readFile ./order-answer.py);
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.order-answer =
        pkgs.runCommand "order-answer"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            program = mkOrderAnswer pkgs;
            fixtures = ../../tests/order-answer;
          }
          ''
            python3 "$fixtures/run.py" "$program/bin/order-answer"
            touch $out
          '';
    };

  flake.modules.homeManager.order-answer =
    hm@{ lib, pkgs, ... }:
    let
      cfg = hm.config.my.orderAnswer;
      port = toString cfg.port;
    in
    {
      options.my.orderAnswer = {
        package = lib.mkOption {
          type = lib.types.package;
          default = mkOrderAnswer pkgs;
          defaultText = lib.literalExpression "order-answer";
        };
        august = lib.mkOption {
          type = lib.types.str;
          description = "The august program that writes the answer.";
        };
        figaro = lib.mkOption {
          type = lib.types.str;
          default = lib.getExe hm.config.my.figaro.package;
          defaultText = lib.literalExpression "lib.getExe config.my.figaro.package";
          description = "The figaro program that tells the question's owner.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 7483;
          description = "Loopback port, the same on both ends of the tunnel.";
        };
        tunnel = lib.mkOption {
          type = lib.types.str;
          example = "edge-host";
          description = "ssh destination that gets the service on its own 127.0.0.1:<port> by a reverse tunnel.";
        };
        origins = lib.mkOption {
          type = lib.types.nonEmptyListOf (lib.types.strMatching "https://[a-z0-9.-]+");
          description = "The pages a call may come from; the record of an answer names the host.";
        };
        path = lib.mkOption {
          type = lib.types.strMatching "/[a-z0-9/-]+";
          default = "/answer";
          description = "Where the edge hands an answer in.";
        };
        placePath = lib.mkOption {
          type = lib.types.strMatching "/[a-z0-9/-]+";
          default = "/place";
          description = "Where the edge hands in the places of moved cards, kept in the form named comedia looks.";
        };
        movePath = lib.mkOption {
          type = lib.types.strMatching "/[a-z0-9/-]+";
          default = "/move";
          description = "Where the edge hands in an issue that shall hang under another one.";
        };
        admin = lib.mkOption {
          type = lib.types.str;
          default = "admin";
          description = "The one Remote-User who may answer.";
        };
        person = lib.mkOption {
          type = lib.types.str;
          description = "Who that is in August: only questions put to this name are answered.";
        };
        edgeSecretFile = lib.mkOption {
          type = lib.types.str;
          default = hm.config.my.figaroFormsBridge.edgeSecretFile;
          defaultText = lib.literalExpression "config.my.figaroFormsBridge.edgeSecretFile";
          description = "File holding the X-Figaro-Edge secret, loaded with LoadCredential; never in the store.";
        };
      };

      config.systemd.user.services = {
        order-answer = {
          Unit = {
            Description = "One person's answers to August questions, moves of issues and places of cards, from ${lib.concatStringsSep " and " cfg.origins}";
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = lib.getExe cfg.package;
            Environment = [
              "FIGARO_NO_SELF_SPAWN=1"
              "ORDER_ANSWER_ADMIN=${cfg.admin}"
              "ORDER_ANSWER_AUGUST=${cfg.august}"
              "ORDER_ANSWER_FIGARO=${cfg.figaro}"
              "ORDER_ANSWER_ORIGINS=${lib.concatStringsSep "," cfg.origins}"
              "ORDER_ANSWER_PATH=${cfg.path}"
              "ORDER_ANSWER_MOVE_PATH=${cfg.movePath}"
              "ORDER_ANSWER_PLACE_PATH=${cfg.placePath}"
              "ORDER_ANSWER_PERSON=${cfg.person}"
              "ORDER_ANSWER_PORT=${port}"
            ];
            LoadCredential = "edge:${cfg.edgeSecretFile}";
            Restart = "always";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            PrivateTmp = true;
            LockPersonality = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6";
            SystemCallArchitectures = "native";
          };
          Install.WantedBy = [ "default.target" ];
        };

        order-answer-tunnel = {
          Unit = {
            Description = "Reverse tunnel: ${cfg.tunnel} 127.0.0.1:${port} -> order-answer";
            After = [ "order-answer.service" ];
            Requires = [ "order-answer.service" ];
            PartOf = [ "order-answer.service" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${lib.getExe pkgs.openssh} -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -R 127.0.0.1:${port}:127.0.0.1:${port} ${cfg.tunnel}";
            Restart = "always";
            RestartSec = 10;
          };
          Install.WantedBy = [ "order-answer.service" ];
        };
      };
    };
}
