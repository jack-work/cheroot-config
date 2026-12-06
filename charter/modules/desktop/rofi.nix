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
  flake.wrapperModules.rofi = ../../wrappers/rofi.nix;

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
              "rofi"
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
      wrapped = config.packages.rofi.outPath;
      linked = [
        "rofi/config.rasi"
        "rofi/kanagawa.rasi"
      ];
    in
    {
      checks.rofi-wrapper-reads-the-baked-config =
        pkgs.runCommand "charter-rofi-wrapper"
          {
            nativeBuildInputs = [
              config.packages.rofi
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
            ];
          }
          ''
            bash ${../../tests/rofi-wrapper.sh} ${config.packages.rofi} ${../../config/rofi} ${pkgs.rofi} | tee $out
            grep -qx ok $out
          '';

      checks.charter-rofi =
        assert lib.assertMsg (builtins.elem wrapped (
          installed "nixos" { }
        )) "a nixos home installs the wrapped rofi";
        assert lib.assertMsg (
          !builtins.elem pkgs.rofi.outPath (installed "nixos" { })
        ) "no home installs a second rofi next to the wrapper";
        assert lib.assertMsg (builtins.all (
          file: !((homeConfig "nixos" { }).xdg.configFile ? ${file})
        ) linked) "a nixos home links no rasi file: the wrapper carries the config and the theme";
        assert lib.assertMsg (builtins.all (
          os:
          let
            home = homeConfig os { };
          in
          home.my.rofi.package == null
          && !builtins.elem wrapped (installed os { })
          && !builtins.elem pkgs.rofi.outPath (installed os { })
          && builtins.all (file: home.xdg.configFile.${file}.source == ../../config + "/${file}") linked
        ) pacmanOses) "pacman's rofi keeps today's rasi files on arch and wsl, and no nix rofi lands there";
        assert lib.assertMsg (
          let
            home = homeConfig "nixos" { my.rofi.package = null; };
          in
          !builtins.elem wrapped (installed "nixos" { my.rofi.package = null; })
          && builtins.all (file: home.xdg.configFile ? ${file}) linked
        ) "my.rofi.package = null leaves rofi to the host and keeps its rasi files";
        pkgs.runCommand "charter-rofi" { } "touch $out";
    };

  flake.modules.homeManager.rofi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.my.rofi.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = if config.my.platform.os == "nixos" then flake.lib.wrapApp "rofi" pkgs else null;
      };

      config = lib.mkMerge [
        { home.packages = lib.optional (config.my.rofi.package != null) config.my.rofi.package; }
        (lib.mkIf (config.my.rofi.package == null) {
          xdg.configFile = {
            "rofi/config.rasi".source = ../../config/rofi/config.rasi;
            "rofi/kanagawa.rasi".source = ../../config/rofi/kanagawa.rasi;
          };
        })
      ];
    };
}
