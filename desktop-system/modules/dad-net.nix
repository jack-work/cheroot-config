{
  flake.modules.homeManager.dad-net =
    { config, ... }:
    let
      home = config.home.homeDirectory;
    in
    {
      systemd.user.services.dad-net = {
        Unit.Description = "dad-net, one run of three looks";
        Service = {
          Type = "oneshot";
          ExecStart = "${home}/dev/dad-net/scan.sh";
          Environment = [ "PATH=${home}/.nix-profile/bin:/run/current-system/sw/bin" ];
          TimeoutStartSec = "20min";
          UMask = "0077";
          Nice = 15;
          CPUWeight = 20;
          IOSchedulingClass = "idle";
        };
      };

      systemd.user.timers.dad-net = {
        Unit.Description = "dad-net, weekly";
        Timer = {
          OnCalendar = "Sun 09:30";
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
}
