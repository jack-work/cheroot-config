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
  flake.wrapperModules.alacritty = ../../wrappers/alacritty.nix;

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
              "alacritty"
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
      pacmanOses = [
        "arch"
        "wsl"
      ];
      installed = os: extra: map (p: p.outPath) (homeConfig os extra).home.packages;
      wrapped = config.packages.alacritty.outPath;
      configText = (import ../../lib/alacritty-config.nix pkgs).text;
    in
    {
      checks.alacritty-wrapper-parses-the-baked-config =
        pkgs.runCommand "charter-alacritty-wrapper"
          {
            nativeBuildInputs = [
              config.packages.alacritty
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.python3
            ];
          }
          ''
            bash ${../../tests/alacritty-wrapper.sh} ${config.packages.alacritty} ${../../config/alacritty/alacritty.toml} ${pkgs.alacritty-theme}/share/alacritty-theme/kanagawa_wave.toml | tee $out
            grep -qx ok $out
          '';

      checks.charter-alacritty =
        assert lib.assertMsg (builtins.elem wrapped (
          installed "nixos" { }
        )) "a nixos home installs the wrapped alacritty";
        assert lib.assertMsg (
          !builtins.elem pkgs.alacritty.outPath (installed "nixos" { })
        ) "no home installs a second alacritty next to the wrapper";
        assert lib.assertMsg (
          !((homeConfig "nixos" { }).xdg.configFile ? "alacritty/alacritty.toml")
        ) "a nixos home links no alacritty.toml: the wrapper carries the config";
        assert lib.assertMsg (builtins.all
          (
            os:
            let
              home = homeConfig os { };
            in
            home.my.alacritty.package == null
            && !builtins.elem wrapped (installed os { })
            && !builtins.elem pkgs.alacritty.outPath (installed os { })
            && home.xdg.configFile."alacritty/alacritty.toml".text == configText
          )
          pacmanOses
        ) "pacman's alacritty keeps today's config file on arch and wsl, and no nix alacritty lands there";
        assert lib.assertMsg (
          let
            home = homeConfig "nixos" { my.alacritty.package = null; };
          in
          !builtins.elem wrapped (installed "nixos" { my.alacritty.package = null; })
          && home.xdg.configFile."alacritty/alacritty.toml".text == configText
        ) "my.alacritty.package = null leaves alacritty to the host and keeps its config file";
        pkgs.runCommand "charter-alacritty" { } "touch $out";
    };

  flake.modules.homeManager.alacritty =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.my.alacritty.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = if config.my.platform.os == "nixos" then flake.lib.wrapApp "alacritty" pkgs else null;
      };

      config = lib.mkMerge [
        { home.packages = lib.optional (config.my.alacritty.package != null) config.my.alacritty.package; }
        (lib.mkIf (config.my.alacritty.package == null) {
          xdg.configFile."alacritty/alacritty.toml".text = (import ../../lib/alacritty-config.nix pkgs).text;
        })
      ];
    };
}
