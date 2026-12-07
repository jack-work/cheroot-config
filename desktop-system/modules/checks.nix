{ inputs, config, ... }:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inherit (pkgs) lib;
      lock = builtins.fromJSON (builtins.readFile ../flake.lock);

      merlinFigaroToolchain = lock.nodes.merlin-figaro.inputs.nixpkgs;

      countRepo =
        repo:
        builtins.length (
          builtins.attrNames (
            lib.filterAttrs (
              k: n:
              k != "root"
              && k != merlinFigaroToolchain
              && ((n.locked.repo or n.original.repo or "") == repo)
            ) lock.nodes
          )
        );

      hmHosts = [
        "marlowe@cheroot"
        "gluck@wsl"
        "gluck@merlin"
      ];

      hmDrvs = builtins.listToAttrs (
        map (name: {
          inherit name;
          value =
            builtins.unsafeDiscardStringContext
              config.flake.homeConfigurations.${name}.activationPackage.drvPath;
        }) hmHosts
      );

      merlinSystem =
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.nixosModules.merlin
            {
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
            }
          ];
        }).config;

      merlinDrv = builtins.unsafeDiscardStringContext merlinSystem.system.build.toplevel.drvPath;
      cherootCfg = config.flake.homeConfigurations."marlowe@cheroot".config;
      applyHosts = builtins.filter (
        name: (config.flake.homeConfigurations.${name}.config.my.kingdom.mode or null) == "apply"
      ) (builtins.attrNames config.flake.homeConfigurations);
      roleFiles =
        hm:
        builtins.filter (n: builtins.match "figaro[^/]*/(roles\\.json|outfits/role-.*)" n != null) (
          builtins.attrNames hm.xdg.configFile
        );
      cherootPkgNames = map lib.getName cherootCfg.home.packages;
      merlinCfg = config.flake.homeConfigurations."gluck@merlin".config;
      merlinPkgNames = map lib.getName merlinCfg.home.packages;
      roleRenderingHosts = builtins.filter (
        name: roleFiles config.flake.homeConfigurations.${name}.config != [ ]
      ) (builtins.attrNames config.flake.homeConfigurations);
    in
    {
      checks.desktop-hosts-eval =
        assert builtins.isString merlinFigaroToolchain;
        assert countRepo "nixpkgs" == 1;
        assert countRepo "home-manager" == 1;
        assert countRepo "import-tree" == 1;
        assert countRepo "hush" == 1;
        assert builtins.elem "kc" merlinPkgNames;
        assert builtins.elem "captains-log" merlinPkgNames;
        assert builtins.elem "muse-code" merlinPkgNames;
        assert builtins.elem "helium-exit" merlinPkgNames;
        assert builtins.elem "muse-code" cherootPkgNames;
        assert builtins.elem "figaro" cherootPkgNames;
        assert builtins.elem "hush" cherootPkgNames;
        assert !(builtins.elem "kc" cherootPkgNames);
        assert !(builtins.elem "captains-log" cherootPkgNames);
        assert merlinSystem.networking.hostName == "merlin";
        assert merlinSystem.systemd.services.keel-door.serviceConfig.User == "keel-door";
        assert !(merlinCfg.systemd.user.services ? keel-door);
        assert !merlinSystem.services.figaro.enable;
        assert lib.versionAtLeast merlinCfg.programs.figaro.package.version "0.106.0";
        assert !(merlinSystem ? home-manager);
        assert !(merlinSystem.systemd.services ? home-manager-gluck);
        assert builtins.elem "home-manager" (map lib.getName merlinCfg.home.packages);
        pkgs.runCommand "desktop-hosts-eval"
          {
            summary = builtins.toJSON {
              inherit hmDrvs merlinDrv;
            };
          }
          ''
            printf '%s\n' "$summary" > $out
          '';

      checks.merlin-figaro-grants = import ../tests/merlin-figaro-grants.nix {
        inherit lib pkgs;
        hm = merlinCfg;
      };

      checks.merlin-ssh-bind = import ../tests/merlin-ssh-bind.nix {
        inherit pkgs;
        merlinSsh = config.flake.modules.nixos.merlin-ssh;
      };

      checks.merlin-tunnels-vm = import ../tests/merlin-tunnels-vm.nix {
        inherit pkgs;
        homeManager = inputs.home-manager;
        homeModules = config.flake.modules.homeManager;
      };

      checks.merlin-keel-door-vm = import ../tests/merlin-keel-door-vm.nix {
        inherit pkgs;
        homeManager = inputs.home-manager;
        homeModules = config.flake.modules.homeManager;
        nixosModules = config.flake.modules.nixos;
      };

      checks.merlin-infra-vm = import ../tests/merlin-infra-vm.nix {
        inherit pkgs;
        nixosModules = config.flake.modules.nixos;
        testIdentity = "${inputs.hush-system}/nix/cred-test-identity.txt";
        testRecipient = "age1q420hq4mgxjlq2nw589e8hehfv3c6ld32z772qldwwlsvg89yqlqcgq8rd";
      };

      checks.kingdom-one-apply-host =
        assert lib.assertMsg (applyHosts == [ "gluck@merlin" ])
          "kingdom apply mode belongs to gluck@merlin alone, found: ${toString applyHosts}";
        assert lib.assertMsg (roleRenderingHosts == [ "gluck@merlin" ])
          "role files belong to gluck@merlin alone, found: ${toString roleRenderingHosts}";
        pkgs.runCommand "kingdom-one-apply-host" { } ''
          echo "apply host: ${toString applyHosts}" > $out
        '';
    };
}
