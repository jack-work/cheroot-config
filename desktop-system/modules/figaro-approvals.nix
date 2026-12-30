{
  flake.modules.homeManager.figaro-approvals =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.figaroApprovals;
    in
    {
      options.my.figaroApprovals = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The figaro-approvals binary (keel jack/approvals).";
        };
        spa = lib.mkOption {
          type = lib.types.path;
          description = "The approvals single-page front end, served at /.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 7482;
        };
        forms = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "@96447061" ];
        };
        admin = lib.mkOption {
          type = lib.types.str;
          default = "admin";
        };
        origin = lib.mkOption {
          type = lib.types.str;
          default = "https://approvals.kelliher.info";
        };
        tunnel = lib.mkOption {
          type = lib.types.str;
          default = "spain";
        };
        ssh = lib.mkOption {
          type = lib.types.str;
          default = lib.getExe' pkgs.openssh "ssh";
        };
      };

      config.systemd.user.services = {
        figaro-approvals = {
          Unit.Description = "figaro owner approvals page (acts as the owner)";
          Service = {
            ExecStart = lib.concatStringsSep " " [
              "${lib.getExe cfg.package} serve"
              "--listen 127.0.0.1:${toString cfg.port}"
              "--peer 127.0.0.1"
              "--forms ${lib.concatStringsSep "," cfg.forms}"
              "--admin ${cfg.admin}"
              "--origin ${cfg.origin}"
              "--spa-dir ${cfg.spa}"
            ];
            LoadCredential = "edge:%h/.config/figaro-approvals/edge-token";
            Restart = "on-failure";
            RestartSec = 5;
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = "read-only";
            ReadWritePaths = "%h/.local/state/figaro-approvals %t";
            LockPersonality = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6";
            SystemCallArchitectures = "native";
            UMask = "0077";
          };
          Install.WantedBy = [ "default.target" ];
        };

        figaro-approvals-tunnel = {
          Unit = {
            Description = "Reverse tunnel: ${cfg.tunnel} 127.0.0.1:${toString cfg.port} -> figaro-approvals";
            After = [
              "network-online.target"
              "figaro-approvals.service"
            ];
            Requires = [ "figaro-approvals.service" ];
            PartOf = [ "figaro-approvals.service" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${cfg.ssh} -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -R 127.0.0.1:${toString cfg.port}:127.0.0.1:${toString cfg.port} ${cfg.tunnel}";
            Restart = "always";
            RestartSec = 10;
          };
          Install.WantedBy = [ "figaro-approvals.service" ];
        };
      };
    };
}
