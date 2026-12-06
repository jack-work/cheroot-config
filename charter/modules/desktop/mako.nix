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
  flake.wrapperModules.mako = ../../wrappers/mako.nix;

  perSystem =
    { config, pkgs, ... }:
    let
      homeConfig =
        os: extra:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: flake.modules.homeManager.${n}) [
              "base"
              "platform"
              "tmux"
              "mako"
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
      pacmanOses = [
        "arch"
        "wsl"
      ];
      installed = os: extra: map (p: p.outPath) (homeConfig os extra).home.packages;
      wrapped = config.packages.mako.outPath;
      makoTerm = config.packages.mako-term.outPath;
    in
    {
      checks.mako-wrapper-parses-the-baked-config =
        pkgs.runCommand "charter-mako-wrapper"
          {
            nativeBuildInputs = [
              config.packages.mako
              pkgs.bash
              pkgs.coreutils
              pkgs.diffutils
              pkgs.gnugrep
            ];
          }
          ''
            bash ${../../tests/mako-wrapper.sh} ${config.packages.mako} ${../../config/mako/config} | tee $out
            grep -qx ok $out
          '';

      checks.charter-mako =
        assert lib.assertMsg (builtins.elem wrapped (
          installed "nixos" { }
        )) "a nixos home installs the wrapped mako";
        assert lib.assertMsg (
          !builtins.elem pkgs.mako.outPath (installed "nixos" { })
        ) "no home installs a second mako next to the wrapper";
        assert lib.assertMsg (
          !((homeConfig "nixos" { }).xdg.configFile ? "mako/config")
        ) "a nixos home links no mako config: the wrapper carries it";
        assert lib.assertMsg (builtins.all
          (
            os:
            let
              home = homeConfig os { };
            in
            home.my.mako.package == null
            && !builtins.elem wrapped (installed os { })
            && !builtins.elem pkgs.mako.outPath (installed os { })
            && home.xdg.configFile."mako/config".source == ../../config/mako/config
          )
          pacmanOses
        ) "pacman's mako keeps today's config file on arch and wsl, and no nix mako lands there";
        assert lib.assertMsg (builtins.all (
          os:
          let
            home = homeConfig os { };
          in
          home.home.file.".config/mako/mako-term.sh".executable
          && home.home.file.".config/mako/mako-term.sh".source == ../../config/mako/mako-term.sh
        ) ([ "nixos" ] ++ pacmanOses)) "mako-term.sh stays linked on every home";
        assert lib.assertMsg (builtins.all (os: builtins.elem makoTerm (installed os { })) (
          [ "nixos" ] ++ pacmanOses
        )) "mako-term stays installed on every home";
        assert lib.assertMsg (
          makoTerm != (pkgs.callPackage ../../pkgs/mako-term.nix { }).outPath
        ) "mako-term opens panes with the wrapped tmux, not a bare one";
        assert lib.assertMsg (
          let
            home = homeConfig "nixos" { my.mako.package = null; };
          in
          !builtins.elem wrapped (installed "nixos" { my.mako.package = null; })
          && home.xdg.configFile ? "mako/config"
        ) "my.mako.package = null leaves mako to the host and keeps its config file";
        pkgs.runCommand "charter-mako" { } "touch $out";
    };

  flake.modules.homeManager.mako =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.my.mako.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = if config.my.platform.os == "nixos" then flake.lib.wrapApp "mako" pkgs else null;
      };

      config = lib.mkMerge [
        {
          home.packages = [
            (pkgs.callPackage ../../pkgs/mako-term.nix {
              tmux = if config.my.tmux.package or null != null then config.my.tmux.package else pkgs.tmux;
            })
          ]
          ++ lib.optional (config.my.mako.package != null) config.my.mako.package;

          home.file.".config/mako/mako-term.sh" = {
            source = ../../config/mako/mako-term.sh;
            executable = true;
          };
        }
        (lib.mkIf (config.my.mako.package == null) {
          xdg.configFile."mako/config".source = ../../config/mako/config;
        })
      ];
    };
}
