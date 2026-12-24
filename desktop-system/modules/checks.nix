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
        "gluck@gluck"
        "marlowe@cheroot"
        "cig@gluck"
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
      gluckCfg = config.flake.homeConfigurations."gluck@gluck".config;
      cherootCfg = config.flake.homeConfigurations."marlowe@cheroot".config;
      gluckPkgNames = map lib.getName gluckCfg.home.packages;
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
      gluckAsApplyHost =
        (config.flake.homeConfigurations."gluck@gluck".extendModules {
          modules = [
            config.flake.modules.homeManager.kingdom
            config.flake.modules.homeManager.roster
            { my.kingdom.mode = "apply"; }
          ];
        }).config;
      outfitSources =
        hm:
        lib.genAttrs (builtins.filter (n: n != "figaro/roles.json") (roleFiles hm)) (
          n: builtins.unsafeDiscardStringContext (toString hm.xdg.configFile.${n}.source)
        );
      manifest =
        hm:
        builtins.removeAttrs (builtins.fromJSON (
          builtins.unsafeDiscardStringContext hm.xdg.configFile."figaro/roles.json".text
        )) [ "figaro" ];
    in
    {
      checks.desktop-hosts-eval =
        assert builtins.isString merlinFigaroToolchain;
        assert countRepo "nixpkgs" == 1;
        assert countRepo "home-manager" == 1;
        assert countRepo "import-tree" == 1;
        assert countRepo "hush" == 1;
        assert builtins.elem "kc" gluckPkgNames;
        assert builtins.elem "captains-log" gluckPkgNames;
        assert builtins.elem "muse-code" gluckPkgNames;
        assert builtins.elem "helium-exit" gluckPkgNames;
        assert builtins.elem "muse-code" cherootPkgNames;
        assert builtins.elem "figaro" cherootPkgNames;
        assert builtins.elem "hush" cherootPkgNames;
        assert !(builtins.elem "kc" cherootPkgNames);
        assert !(builtins.elem "captains-log" cherootPkgNames);
        assert merlinSystem.networking.hostName == "merlin";
        assert !merlinSystem.services.figaro.enable;
        assert lib.versionAtLeast merlinCfg.programs.figaro.package.version "0.104.11";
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

      checks.kingdom-one-apply-host =
        assert lib.assertMsg (applyHosts == [ "gluck@merlin" ])
          "kingdom apply mode belongs to gluck@merlin alone, found: ${toString applyHosts}";
        assert lib.assertMsg (roleFiles gluckCfg == [ ])
          "gluck@gluck renders role files: ${toString (roleFiles gluckCfg)}";
        assert lib.assertMsg (roleFiles merlinCfg != [ ]) "Merlin renders no role files";
        assert lib.assertMsg (
          outfitSources merlinCfg == outfitSources gluckAsApplyHost
          && manifest merlinCfg == manifest gluckAsApplyHost
        ) "Merlin's role render differs from gluck's";
        pkgs.runCommand "kingdom-one-apply-host" { } ''
          echo "apply host: ${toString applyHosts}" > $out
        '';
    };
}
