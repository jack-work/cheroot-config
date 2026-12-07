{
  flake.modules.homeManager.figaro-endpoint =
    { lib, pkgs, ... }:
    {
      systemd.user.services = {
        figaro-endpoint-tunnel = {
          Unit = {
            Description = "Reverse tunnel: spain 127.0.0.1:7446 -> figaro's bearer web endpoint, for figaro-gateway";
            After = [ "network-online.target" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${lib.getExe' pkgs.openssh "ssh"} -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StreamLocalBindUnlink=yes -R 127.0.0.1:7446:%t/figaro/web.sock spain";
            Restart = "always";
            RestartSec = 10;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };

  flake.modules.nixos.figaro-web-serve =
    { config, lib, ... }:
    let
      cfg = config.my.figaroWebServe;
      tailscale = "${config.services.tailscale.package}/bin/tailscale";
      uid = config.users.users.${cfg.user}.uid;
      socket = "/run/user/${toString uid}/figaro/web.sock";
    in
    {
      options.my.figaroWebServe.user = lib.mkOption {
        type = lib.types.str;
        description = "The account whose figaro daemon listens on web.sock under /run/user/<uid>.";
      };

      config = {
        assertions = [
          {
            assertion = uid != null;
            message = "my.figaroWebServe.user needs a fixed uid, the web socket path is /run/user/<uid>/figaro/web.sock.";
          }
        ];

        systemd.services.figaro-web-serve = {
          description = "figaro's bearer web endpoint on the tailnet only: https 7445 -> the daemon's web.sock";
          wantedBy = [ "multi-user.target" ];
          requires = [ "tailscaled.service" ];
          after = [ "tailscaled.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = "90s";
            ExecStartPre = "${tailscale} wait --timeout=60s";
            ExecStart = "${tailscale} serve --bg --https=7445 unix:${socket}";
            ExecStop = "${tailscale} serve --https=7445 off";
          };
        };
      };
    };
}
