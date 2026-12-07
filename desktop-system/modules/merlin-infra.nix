{ inputs, ... }:
{
  flake.modules.nixos.merlin-infra =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.my.merlinInfra;
      resolvConf = "hush/resolv.conf";
    in
    {
      imports = [ inputs.hush-system.nixosModules.hush ];

      options.my.merlinInfra = {
        owner = lib.mkOption {
          type = lib.types.str;
          description = "The person who signs instances in on the drop box.";
        };
        hushRecipient = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "age1[0-9a-z]+");
          default = null;
          description = "Public half of the system hush identity, printed by the owner's seal step.";
        };
        hushIdentity = lib.mkOption {
          type = lib.types.str;
          default = "/etc/credstore.encrypted/hush-identity";
          description = "The system hush identity, sealed by systemd-creds under the name identity.";
        };
      };

      config = {
        services.hush = {
          enable = config.services.hush.instances != { };
          recipient = lib.mkIf (cfg.hushRecipient != null) cfg.hushRecipient;
          identityFile = cfg.hushIdentity;
          identityEncrypted = true;
          credUsers = [ ];
          dropUsers = [ cfg.owner ];
          egress = {
            fence = true;
            dnsmasq = true;
            resolvers = [ "127.0.0.1" ];
          };
        };

        assertions = [
          {
            assertion = !config.services.hush.enable || cfg.hushRecipient != null;
            message = "my.merlinInfra.hushRecipient is unset: the owner's seal step (captains-log 2026/12/06/merlin-infra-owner-steps.md, step 1) prints it";
          }
        ];

        services.dnsmasq = lib.mkIf config.services.hush.enable {
          enable = true;
          resolveLocalQueries = false;
          settings = {
            listen-address = "127.0.0.1";
            bind-interfaces = true;
            no-resolv = true;
            server = [ "127.0.0.53" ];
          };
        };

        environment.etc.${resolvConf} = lib.mkIf config.services.hush.enable {
          text = "nameserver 127.0.0.1\n";
        };

        systemd.services.hush = lib.mkIf config.services.hush.enable {
          serviceConfig.BindReadOnlyPaths = [ "/etc/${resolvConf}:/etc/resolv.conf" ];
        };
      };
    };
}
