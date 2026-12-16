{ inputs, ... }:
{
  flake.modules.homeManager.figscope =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.figscope;
      args = [
        "-listen ${cfg.listen}"
        "-otlp-http ${cfg.otlpHttp}"
        "-otlp-grpc ${cfg.otlpGrpc}"
        "-tail ${cfg.tail}"
        "-tail-signals traces"
        "-forward ${cfg.forward}"
        "-forward-token-cmd '${cfg.forwardTokenCommand}'"
        "-pager-alert-cmd \"${cfg.pagerAlertCommand}\""
        "-db-budget-mb ${toString cfg.dbBudgetMb}"
      ];
    in
    {
      options.my.figscope = {
        package = lib.mkOption {
          type = lib.types.package;
          default = inputs.figscope.packages.${pkgs.stdenv.hostPlatform.system}.figscope;
        };
        stateDir = lib.mkOption {
          type = lib.types.str;
          default = "%h/.local/state/figscope";
          description = "Holds figscope.db and spool/; exported as STATE_DIRECTORY because the spool path has no flag.";
        };
        listen = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1:4380";
        };
        otlpHttp = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1:4318";
        };
        otlpGrpc = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1:4317";
        };
        tail = lib.mkOption {
          type = lib.types.str;
          default = "%h/.local/state/figaro";
        };
        forward = lib.mkOption {
          type = lib.types.str;
          default = "https://scope-ingest.kelliher.info";
        };
        forwardTokenCommand = lib.mkOption {
          type = lib.types.str;
          default = "%h/go/bin/hush oauth get figscope-drop";
        };
        dbBudgetMb = lib.mkOption {
          type = lib.types.ints.positive;
          default = 256;
          description = "figscope.db's size budget in MB: the oldest whole days go first when over it. figscope 0.10 defaults to no budget, so every host names its own; 256 keeps about 7 days on Merlin, inside the 512M unit's page cache, and Spain's scope-ingest keeps the long history.";
        };
        pagerAlertCommand = lib.mkOption {
          type = lib.types.str;
          default = "%h/.nix-profile/bin/figaro send -f --id @ee927149 --stdin";
        };
      };

      config.systemd.user.services.figscope = {
        Unit.Description = "figscope: figaro telemetry collector and dashboards (http://${cfg.listen})";
        Service = {
          ExecStart = lib.concatStringsSep " " ([ "${cfg.package}/bin/figscope" ] ++ args);
          Environment = [ "STATE_DIRECTORY=${cfg.stateDir}" ];
          Restart = "on-failure";
          RestartSec = 5;
          MemoryMax = "512M";
          Nice = 5;
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
