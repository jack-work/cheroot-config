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
      imports = [ inputs.figscope.homeManagerModules.default ];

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
          description = "figscope.db's size budget in MB: the oldest whole days go first when over it. figscope 0.10 defaults to no budget, so every host names its own; 256 keeps about 7 days on Merlin, its page cache under the unit's MemoryHigh, and Spain's scope-ingest keeps the long history.";
        };
        pagerAlertCommand = lib.mkOption {
          type = lib.types.str;
          default = "%h/.nix-profile/bin/figaro send -f --id @ee927149 --stdin";
        };
        memoryHigh = lib.mkOption {
          type = lib.types.str;
          default = "512M";
          description = "Above this the kernel reclaims the unit's page cache (the database, about 240 MB of clean pages) and throttles rather than kills; each crossing counts in memory.events high.";
        };
        memoryMax = lib.mkOption {
          type = lib.types.str;
          default = "1G";
          description = "Headroom for figscope's short allocation bursts: the 5 s sampler saw anon reach 344 MiB, while the cgroup's memory.peak on 0.10.1 reached 828 MB unseen (2026-12-17).";
        };
      };

      config.services.figscope = {
        inherit (cfg) package;
        roster = {
          enable = true;
          figaro = "%h/.nix-profile/bin/figaro";
          otlp = "http://${cfg.otlpHttp}";
          every = "60s";
        };
      };

      config.systemd.user.services.figscope = {
        Unit.Description = "figscope: figaro telemetry collector and dashboards (http://${cfg.listen})";
        Service = {
          ExecStart = lib.concatStringsSep " " ([ "${cfg.package}/bin/figscope" ] ++ args);
          Environment = [ "STATE_DIRECTORY=${cfg.stateDir}" ];
          Restart = "on-failure";
          RestartSec = 5;
          MemoryHigh = cfg.memoryHigh;
          MemoryMax = cfg.memoryMax;
          Nice = 5;
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
