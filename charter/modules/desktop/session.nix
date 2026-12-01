{ config, ... }:
let
  inherit (config.flake.lib) linkDir;
in
{
  flake.modules.homeManager.graphical =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      home.packages = lib.optionals (config.my.platform.os == "nixos") [
        pkgs.xdg-utils
        pkgs.libsForQt5.qt5ct
      ];

      home.sessionVariables = {
        QT_QPA_PLATFORMTHEME = "qt5ct";
        TERM = "alacritty";
      };

      xdg.configFile = linkDir ../../config/fish/conf.d-graphical "fish/conf.d";
      home.file = linkDir ../../config/bash/bashrc.d-graphical ".bashrc.d";

      dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";
    };
}
