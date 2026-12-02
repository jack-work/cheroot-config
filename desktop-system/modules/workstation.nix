{ inputs, config, ... }:
let
  aspects = config.flake.lib;
  homeModules = config.flake.modules.homeManager;
  nixosModules = config.flake.modules.nixos;
in
{
  flake.modules.homeManager.workstation = {
    imports = map (name: homeModules.${name}) (
      builtins.filter (name: name != "hush") aspects.coreAspects
      ++ aspects.nixosDesktopAspects
      ++ [
        "desktop"
        "commander"
        "school-tools"
      ]
    );
    home = {
      username = "jack";
      homeDirectory = "/home/jack";
    };
    my.figaro.package = null;
  };

  flake.modules.nixos.workstation =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        inputs.merlin-figaro.nixosModules.default
        nixosModules.system-base
        nixosModules.system-desktop
      ];
      time.timeZone = "America/New_York";
      nix.settings.experimental-features = [
        "nix-command"
        "flakes"
      ];
      nixpkgs.config.allowUnfree = true;
      users.users.jack = {
        isNormalUser = true;
        uid = 1000;
        home = "/home/jack";
        group = "jack";
        extraGroups = [ "wheel" ] ++ lib.optional config.networking.networkmanager.enable "networkmanager";
        shell = pkgs.fish;
      };
      users.groups.jack.gid = 1000;
      programs.fish.enable = true;
      programs._1password-gui.polkitPolicyOwners = [ "jack" ];
      services.figaro.enable = lib.mkForce false;
      systemd.services.systemd-hibernate.enable = false;
      systemd.services.systemd-hybrid-sleep.enable = false;
      systemd.services.systemd-suspend-then-hibernate.enable = false;
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.jack = homeModules.workstation;
      };
      system.stateVersion = lib.mkDefault "26.11";
    };
}
