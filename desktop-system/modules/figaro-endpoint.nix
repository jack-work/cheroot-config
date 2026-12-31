{ inputs, ... }:
{
  flake.modules.homeManager.figaro-endpoint =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.figaroEndpoint;
      hush = lib.getExe cfg.hush;
      troupe = "%h/.local/state/figaro/troupe/kelliher";
      unit = description: exec: extra: {
        Unit = {
          Description = description;
          StartLimitIntervalSec = 0;
        };
        Service = {
          ExecStart = exec;
          Restart = "always";
          RestartSec = 5;
          UMask = "0077";
          NoNewPrivileges = true;
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
        }
        // extra;
        Install.WantedBy = [ "default.target" ];
      };
    in
    {
      options.my.figaroEndpoint.hush = lib.mkOption {
        type = lib.types.package;
        default = inputs.merlin-hush.packages.${pkgs.stdenv.hostPlatform.system}.default;
      };

      config.systemd.user.services = {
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
        hush-workload =
          unit "hush workload: certificates for the programs of this user"
            "${hush} workload serve --trust-domain kelliher --node 432732ed-17b8-4967-8cdf-576b6da4c5c6 --root-cert ${troupe}/root.crt --intermediate-cert ${troupe}/intermediate.crt --intermediate-key %d/intermediate --socket %t/hush/workload.sock"
            {
              LoadCredential = "intermediate:${troupe}/intermediate.key";
              RestrictAddressFamilies = "AF_UNIX";
              MemoryMax = "64M";
            };
        hush-mtls-figaro =
          unit "mutual TLS from Spain's gateways to figaro's socket"
            "${hush} workload accept --listen 100.92.208.109:7447 --to %t/figaro/gateway.sock --peer spiffe://kelliher/node/cccb44ac-420c-4d2f-b39a-78ab25c426bf/unit/hush-mtls-dial-figaro.service"
            {
              RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6";
              MemoryMax = "256M";
            };
      };
    };
}
