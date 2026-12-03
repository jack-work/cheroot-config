{ inputs, ... }:
{
  flake.modules.nixos.merlin-ssh =
    { config, lib, ... }:
    let
      cfg = config.my.merlinSsh;
      builder = cfg.builder;
      fallback = cfg.fallback;
      tailscale = "${config.services.tailscale.package}/bin/tailscale";
      builderKeyLine = ''restrict,from="${builder.clientAddress}",command="${builder.daemon} --stdio" ${builder.clientKey}'';
    in
    {
      options.my.merlinSsh = {
        listenAddress = lib.mkOption {
          type = lib.types.str;
          description = "The node's tailnet address. sshd listens on it alone.";
        };
        builder = {
          user = lib.mkOption {
            type = lib.types.str;
            default = "nixremote";
          };
          port = lib.mkOption {
            type = lib.types.port;
            description = "The builder's sshd port on the tailnet address, off 22 so Tailscale SSH can hold it.";
          };
          clientKey = lib.mkOption {
            type = lib.types.str;
            description = "The client's ssh public key line (type, key, comment).";
          };
          clientSigningKey = lib.mkOption {
            type = lib.types.str;
            description = "The client's nix signing public key. Its builds are accepted as inputs; the user stays untrusted.";
          };
          clientAddress = lib.mkOption {
            type = lib.types.str;
            description = "The one address the client connects from.";
          };
          daemon = lib.mkOption {
            type = lib.types.str;
            default = "/run/current-system/sw/bin/nix-daemon";
          };
          cpuWeight = lib.mkOption {
            type = lib.types.int;
            default = 20;
          };
          ioWeight = lib.mkOption {
            type = lib.types.int;
            default = 20;
          };
        };
        fallback = {
          user = lib.mkOption {
            type = lib.types.str;
            description = "The account that logs in through openssh when Tailscale SSH cannot be used.";
          };
          port = lib.mkOption {
            type = lib.types.port;
            description = "The fallback's port on the tailnet address.";
          };
          clientAddress = lib.mkOption {
            type = lib.types.str;
            description = "The one address the account may connect from.";
          };
          clientKeys = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            description = "Public key lines (type, key, comment) the account logs in with. While empty, sshd admits nobody as the account.";
          };
        };
      };

      config = lib.mkMerge [
        (inputs.charter.lib.tailnetAllow {
          inherit config;
          from = [ builder.clientAddress ];
          port = builder.port;
        })
        (inputs.charter.lib.tailnetAllow {
          inherit config;
          from = [ fallback.clientAddress ];
          port = fallback.port;
        })
        {
          users.groups.${builder.user} = { };
          users.users.${builder.user} = {
            isSystemUser = true;
            group = builder.user;
            shell = "/run/current-system/sw/bin/bash";
            openssh.authorizedKeys.keys = [ builderKeyLine ];
          };
          nix.settings.extra-trusted-public-keys = [ builder.clientSigningKey ];
          systemd.services.nix-daemon.serviceConfig = {
            CPUWeight = builder.cpuWeight;
            IOWeight = builder.ioWeight;
          };
          services.openssh = {
            ports = [ ];
            listenAddresses = [
              {
                addr = cfg.listenAddress;
                port = builder.port;
              }
              {
                addr = cfg.listenAddress;
                port = fallback.port;
              }
            ];
            extraConfig = lib.mkAfter ''
              Match LocalPort ${toString fallback.port}
                AllowUsers ${fallback.user}@${fallback.clientAddress}
                DenyUsers ${builder.user}
                AuthenticationMethods publickey
                AuthorizedKeysFile /etc/ssh/authorized_keys.d/%u
            '';
          };
          users.users.${fallback.user}.openssh.authorizedKeys.keys = map (
            key: ''from="${fallback.clientAddress}" ${key}''
          ) fallback.clientKeys;
          services.tailscale.extraSetFlags = [ "--ssh" ];
          systemd.services.sshd = {
            wants = [ "tailscaled.service" ];
            after = [ "tailscaled.service" ];
            serviceConfig.ExecStartPre = [ "${tailscale} wait --timeout=60s" ];
          };
        }
      ];
    };
}
