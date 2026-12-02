{
  flake.modules.homeManager.figaro-door =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.figaroDoor;
      onArch = config.my.platform.os == "arch";
    in
    {
      options.my.figaroDoor = {
        ssh = lib.mkOption {
          type = lib.types.str;
          default = if onArch then "/usr/bin/ssh" else lib.getExe' pkgs.openssh "ssh";
        };
        tailscale = lib.mkOption {
          type = lib.types.str;
          default = if onArch then "/usr/bin/tailscale" else "/run/current-system/sw/bin/tailscale";
        };
      };

      config.systemd.user.services = {
        figaro-web-serve = {
          Unit.Description = "figaro's bearer web door on the tailnet only: https 7445 -> the daemon's web.sock";
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${cfg.tailscale} serve --bg --https=7445 unix:%t/figaro/web.sock";
            ExecStop = "${cfg.tailscale} serve --https=7445 off";
          };
          Install.WantedBy = [ "default.target" ];
        };

        figaro-door-tunnel = {
          Unit = {
            Description = "Reverse tunnel: spain 127.0.0.1:7446 -> figaro's bearer web door, for figaro-gateway";
            After = [ "network-online.target" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${cfg.ssh} -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StreamLocalBindUnlink=yes -R 127.0.0.1:7446:%t/figaro/web.sock spain";
            Restart = "always";
            RestartSec = 10;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
