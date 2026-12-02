{ inputs, config, ... }:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inherit (pkgs) lib;
      lock = builtins.fromJSON (builtins.readFile ../flake.lock);

      countRepo =
        repo:
        builtins.length (
          builtins.attrNames (
            lib.filterAttrs (k: n: k != "root" && ((n.locked.repo or n.original.repo or "") == repo)) lock.nodes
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
      merlinRoleFiles =
        roleFiles config.flake.homeConfigurations."gluck@merlin".config
        ++ roleFiles merlinSystem.home-manager.users.gluck;
      cherootPkgNames = map lib.getName cherootCfg.home.packages;
    in
    {
      checks.desktop-hosts-eval =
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
        assert lib.versionAtLeast merlinSystem.home-manager.users.gluck.programs.figaro.package.version "0.100.0";
        pkgs.runCommand "desktop-hosts-eval"
          {
            summary = builtins.toJSON {
              inherit hmDrvs merlinDrv;
            };
          }
          ''
            printf '%s\n' "$summary" > $out
          '';

      checks.kingdom-one-apply-host =
        assert lib.assertMsg (applyHosts == [ "gluck@gluck" ])
          "kingdom apply mode belongs to gluck@gluck alone, found: ${toString applyHosts}";
        assert lib.assertMsg (merlinRoleFiles == [ ])
          "Merlin renders role files: ${toString merlinRoleFiles}";
        assert lib.assertMsg (roleFiles gluckCfg != [ ]) "gluck@gluck renders no role files";
        pkgs.runCommand "kingdom-one-apply-host" { } ''
          echo "apply host: ${toString applyHosts}" > $out
        '';
    };
}
