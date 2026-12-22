let
  mkMemoryWarn =
    pkgs: figaro:
    pkgs.writeShellApplication {
      name = "figaro-memory-warn";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.findutils
        pkgs.gawk
        pkgs.gnugrep
        pkgs.gnused
        figaro
      ];
      bashOptions = [ ];
      text = builtins.readFile ./fleet-limits/figaro-memory-warn.bash;
    };
in
{
  flake.modules.homeManager.fleet-limits =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.fleetLimits;
      gib = size: lib.toInt (lib.removeSuffix "G" size);
      memory = {
        memoryHigh = lib.mkOption { type = lib.types.str; };
        memoryMax = lib.mkOption { type = lib.types.str; };
      };
      memoryDropIn = unit: section: limits: {
        "systemd/user/${unit}.d/40-memory.conf".text = lib.generators.toINI { } {
          ${section} = {
            MemoryHigh = limits.memoryHigh;
            MemoryMax = limits.memoryMax;
          };
        };
      };
    in
    {
      options.my.fleetLimits = {
        daemon = memory // {
          warnAt = lib.mkOption {
            type = lib.types.str;
            description = "Working set (memory.current less inactive page cache) at which notify hears of it. Below toolsHigh, so a climb is seen before the kernel throttles the tools.";
          };
          toolsHigh = lib.mkOption {
            type = lib.types.str;
            description = "The MemoryHigh figaro gives its tools' cgroup, [tools.cgroup] parent_memory_high in its config.toml. Named here for the checks and the warning; figaro applies it, and figaro-memory-warn tells notify when the live value differs.";
          };
          notify = lib.mkOption {
            type = lib.types.str;
            default = "@86e182fcf2629937d3a5928dd5701a6d";
            description = "The role a climb is sent to.";
          };
        };
        heavy = memory // {
          cpuWeight = lib.mkOption { type = lib.types.ints.positive; };
          ioWeight = lib.mkOption { type = lib.types.ints.positive; };
        };
      };

      config.assertions = [
        {
          assertion =
            gib cfg.daemon.warnAt < gib cfg.daemon.toolsHigh
            && gib cfg.daemon.toolsHigh < gib cfg.daemon.memoryMax;
          message = "my.fleetLimits.daemon needs warnAt below toolsHigh, and toolsHigh below memoryMax.";
        }
      ];

      config.systemd.user.services.figaro-memory-warn = {
        Unit.Description = "tell ${cfg.daemon.notify} when figaro.service's working set passes ${cfg.daemon.warnAt}";
        Service = {
          ExecStart = "${lib.getExe (mkMemoryWarn pkgs config.programs.figaro.package)} /sys/fs/cgroup/user.slice/user-%U.slice/user@%U.service/app.slice/figaro.service ${cfg.daemon.warnAt} ${cfg.daemon.toolsHigh} ${cfg.daemon.memoryMax} ${cfg.daemon.notify}";
          Environment = [ "FIGARO_NO_SELF_SPAWN=1" ];
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = [ "default.target" ];
      };

      config.xdg.dataFile =
        memoryDropIn "figaro.service" "Service" cfg.daemon
        // memoryDropIn "fleet-heavy.slice" "Slice" cfg.heavy
        // {
          "systemd/user/fleet-heavy.slice".text = lib.generators.toINI { } {
            Unit.Description = "Fleet heavy jobs (builds, tests, VMs, browsers), low CPU weight so the desktop and daemon stay responsive";
            Slice = {
              CPUWeight = cfg.heavy.cpuWeight;
              IOWeight = cfg.heavy.ioWeight;
            };
          };
        };
    };

  perSystem =
    { pkgs, ... }:
    {
      checks.figaro-memory-warn =
        pkgs.runCommand "figaro-memory-warn"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.findutils
              pkgs.gawk
              pkgs.gnugrep
              pkgs.gnused
            ];
          }
          ''
            bash ${../tests/figaro-memory-warn.sh} ${./fleet-limits/figaro-memory-warn.bash} > $out || { cat $out; exit 1; }
          '';
    };
}
