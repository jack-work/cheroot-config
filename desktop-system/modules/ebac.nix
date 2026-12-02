{ inputs, ... }:
{
  flake.modules.homeManager.ebac =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.ebac;
    in
    {
      options.my.ebac = {
        package = lib.mkOption {
          type = lib.types.package;
          default = inputs.ebac.packages.${pkgs.stdenv.hostPlatform.system}.ebac;
        };
        daemon = {
          enable = lib.mkEnableOption "ebacd, the one scheduler for every critic's round";
          environment = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "ebacd's environment; its PATH must hold figaro and gh.";
          };
        };
      };

      config = lib.mkMerge [
        { home.packages = [ cfg.package ]; }
        (lib.mkIf cfg.daemon.enable {
          systemd.user.services.ebacd = {
            Unit = {
              Description = "ebacd: schedule every ebac critic's round under the shared budget";
              After = [ "network-online.target" ];
            };
            Service = {
              ExecStart = "${lib.getExe cfg.package} daemon";
              Restart = "always";
              RestartSec = 10;
              Environment = [
                "NO_COLOR=1"
                "GH_PAGER="
              ]
              ++ lib.mapAttrsToList (name: value: "${name}=${value}") cfg.daemon.environment;
            };
            Install.WantedBy = [ "default.target" ];
          };
        })
      ];
    };
}
