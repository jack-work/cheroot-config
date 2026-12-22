{
  flake.modules.homeManager.fleet-limits =
    { config, lib, ... }:
    let
      cfg = config.my.fleetLimits;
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
        daemon = memory;
        heavy = memory // {
          cpuWeight = lib.mkOption { type = lib.types.ints.positive; };
          ioWeight = lib.mkOption { type = lib.types.ints.positive; };
        };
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
}
