{
  flake.modules.homeManager.figaro-endpoint =
    { lib, pkgs, ... }:
    {
      systemd.user.services = {
        figaro-endpoint-tunnel = {
          Unit = {
            Description = "Reverse tunnel: spain 127.0.0.1:7446 -> figaro's web endpoint, for the two gateways alone";
            After = [ "network-online.target" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${lib.getExe' pkgs.openssh "ssh"} -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StreamLocalBindUnlink=yes -R 127.0.0.1:7446:%t/figaro/gateway.sock spain";
            Restart = "always";
            RestartSec = 10;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
