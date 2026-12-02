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
    my.figaro.package = null;
  };

  flake.modules.nixos.workstation =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      user = config.my.workstation.user;
    in
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        inputs.merlin-figaro.nixosModules.default
        nixosModules.system-base
        nixosModules.system-desktop
      ];

      options.my.workstation.user = lib.mkOption {
        type = lib.types.strMatching "[a-z_][a-z0-9_-]*";
        description = "The uid 1000 account, whose home is /home/<user>.";
      };

      config = {
        time.timeZone = "America/New_York";
        nix.settings.experimental-features = [
          "nix-command"
          "flakes"
        ];
        nixpkgs.config.allowUnfree = true;
        users.users.${user} = {
          isNormalUser = true;
          uid = 1000;
          home = "/home/${user}";
          group = user;
          extraGroups = [ "wheel" ] ++ lib.optional config.networking.networkmanager.enable "networkmanager";
          shell = pkgs.fish;
        };
        users.groups.${user}.gid = 1000;
        programs.fish.enable = true;
        programs._1password-gui.polkitPolicyOwners = [ user ];
        services.figaro.enable = lib.mkForce false;
        systemd.services.systemd-hibernate.enable = false;
        systemd.services.systemd-hybrid-sleep.enable = false;
        systemd.services.systemd-suspend-then-hibernate.enable = false;
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          users.${user} = homeModules.workstation;
        };
        system.stateVersion = lib.mkDefault "26.11";
      };
    };
}
