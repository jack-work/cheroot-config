{ inputs, ... }:
{
  flake.modules.nixos.merlin-ssh =
    { config, lib, ... }:
    let
      cfg = config.my.merlinSsh;
      builder = cfg.builder;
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
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "The client's nix signing public key. Its builds are accepted as inputs; the user stays untrusted. Null trusts none of them.";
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
      };

      config = lib.mkMerge [
        (inputs.charter.lib.tailnetAllow {
          inherit config;
          from = [ builder.clientAddress ];
          port = builder.port;
        })
        {
          users.groups.${builder.user} = { };
          users.users.${builder.user} = {
            isSystemUser = true;
            group = builder.user;
            shell = "/run/current-system/sw/bin/bash";
            openssh.authorizedKeys.keys = [ builderKeyLine ];
          };
          nix.settings.extra-trusted-public-keys = lib.optional (
            builder.clientSigningKey != null
          ) builder.clientSigningKey;
          systemd.services.nix-daemon.serviceConfig = {
            CPUWeight = builder.cpuWeight;
            IOWeight = builder.ioWeight;
          };
          services.openssh = {
            startWhenNeeded = true;
            ports = [ ];
            listenAddresses = [
              {
                addr = cfg.listenAddress;
                port = builder.port;
              }
            ];
          };
          systemd.sockets.sshd.socketConfig.FreeBind = true;
          services.tailscale.extraSetFlags = [ "--ssh" ];
        }
      ];
    };
}
