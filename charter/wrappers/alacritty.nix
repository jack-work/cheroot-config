{
  pkgs,
  wlib,
  ...
}:
{
  imports = [ wlib.wrapperModules.alacritty ];

  settings = (import ../lib/alacritty-config.nix pkgs).settings;
}
