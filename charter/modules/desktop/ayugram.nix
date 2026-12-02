{
  flake.modules.homeManager.ayugram =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      home.packages = lib.optionals (config.my.platform.os == "nixos") [ pkgs.ayugram-desktop ];
      my.preflight.pacman = lib.optionals (config.my.platform.os == "arch") [ "ayugram-desktop-bin" ];
    };
}
