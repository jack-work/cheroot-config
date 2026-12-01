{ inputs, config, ... }:
let
  merlinHome =
    { pkgs, ... }:
    {
      my.commander = {
        instance = "merlin";
        package = inputs.merlin-figaro.packages.${pkgs.stdenv.hostPlatform.system}.figaro;
        bootstrapDoc = "docs/migration/merlin-bootstrap.md";
        skills.merlin-setup = ../../config/figaro/merlin-setup.md;
      };
      my.niri.extra = ''
        output "Dell Inc. DELL U2719D DDZQJS2" {
            mode "2560x1440@59.951"
            position x=0 y=0
        }
        output "Lenovo Group Limited LEN P27h-10 0x58314841" {
            mode "2560x1440@59.951"
            position x=0 y=1440
        }
      '';
    };

  workstation = config.flake.modules.nixos.workstation;
  workstationHome = config.flake.modules.homeManager.workstation;
in
{
  flake.modules.homeManager.merlin = {
    imports = [
      workstationHome
      merlinHome
    ];
  };
  flake.homeConfigurations = config.flake.lib.mkHost {
    user = "jack";
    host = "merlin";
    aspects = [ "merlin" ];
  };

  flake.nixosModules.merlin =
    { config, ... }:
    {
      imports = [ workstation ];
      networking = {
        hostName = "merlin";
        networkmanager = {
          enable = true;
          wifi.backend = "iwd";
        };
      };
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.nvidia = {
        modesetting.enable = true;
        open = true;
        package = config.boot.kernelPackages.nvidiaPackages.stable;
      };
      home-manager.users.jack = merlinHome;
    };
}
