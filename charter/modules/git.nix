{
  inputs,
  config,
  lib,
  ...
}:
let
  flake = config.flake;
in
{
  flake.wrapperModules.git = ../wrappers/git.nix;

  perSystem =
    { pkgs, ... }:
    let
      homeConfig =
        os: extra:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: flake.modules.homeManager.${n}) [
              "base"
              "platform"
              "git"
            ]
            ++ [
              {
                home.username = "operator";
                home.homeDirectory = "/home/operator";
                my.platform.os = os;
              }
              extra
            ];
        }).config;
      oses = [
        "nixos"
        "arch"
        "wsl"
      ];
      identity = {
        my.git = {
          userName = "Synthetic Name";
          userEmail = "synthetic@example.invalid";
          defaultBranch = "synthetic-trunk";
        };
      };
      installed = os: extra: map (p: p.outPath) (homeConfig os extra).home.packages;
      wrapped = os: extra: (homeConfig os extra).my.git.package.outPath;
      sample = (homeConfig "nixos" identity).my.git.package;
    in
    {
      checks.git-wrapper-reads-and-writes-config =
        pkgs.runCommand "charter-git-wrapper"
          {
            nativeBuildInputs = [
              sample
              pkgs.bash
              pkgs.coreutils
              pkgs.gh
              pkgs.gnugrep
              pkgs.util-linux
            ];
          }
          ''
            bash ${../tests/git-wrapper.sh} ${sample} | tee $out
            grep -qx ok $out
          '';

      checks.charter-git =
        assert lib.assertMsg (builtins.all (
          os: builtins.elem (wrapped os identity) (installed os identity)
        ) oses) "every home installs the wrapped git";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem pkgs.git.outPath (installed os identity)
        ) oses) "no home installs a second git next to the wrapper";
        assert lib.assertMsg (builtins.all
          (
            os:
            let
              home = homeConfig os identity;
            in
            !home.programs.git.enable && !home.programs.delta.enable && !(home.xdg.configFile ? "git/config")
          )
          oses
        ) "no home links a git config or enables programs.git or programs.delta: the wrapper carries them";
        assert lib.assertMsg (builtins.all (
          os: builtins.elem pkgs.delta.outPath (installed os identity)
        ) oses) "delta stays on the PATH of every shell, not only of git";
        assert lib.assertMsg (builtins.all (
          os: wrapped os identity != wrapped os { }
        ) oses) "the identity reaches the wrapper";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem (wrapped os identity) (installed os (identity // { my.git.package = null; }))
        ) oses) "my.git.package = null leaves git to the host";
        pkgs.runCommand "charter-git" { } "touch $out";
    };

  flake.modules.nixos.git = {
    programs.git.enable = true;
  };

  flake.modules.homeManager.git =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.git;
      userSettings =
        lib.optionalAttrs (cfg.userName != null) { name = cfg.userName; }
        // lib.optionalAttrs (cfg.userEmail != null) { email = cfg.userEmail; };
    in
    {
      options.my.git = {
        userName = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
        };
        userEmail = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
        };
        defaultBranch = lib.mkOption {
          type = lib.types.str;
          default = "master";
        };
        package = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = flake.lib.wrapAppWith "git" pkgs {
            settings = lib.optionalAttrs (userSettings != { }) { user = userSettings; } // {
              init.defaultBranch = cfg.defaultBranch;
            };
          };
        };
      };

      config.home.packages = lib.optional (cfg.package != null) cfg.package ++ [ pkgs.delta ];
    };
}
