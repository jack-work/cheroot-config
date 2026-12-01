{
  flake.modules.homeManager.alacritty =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      home.packages = lib.optionals (config.my.platform.os == "nixos") [ pkgs.alacritty ];
      xdg.configFile."alacritty/alacritty.toml".text =
        builtins.replaceStrings
          [ "@KANAGAWA@" ]
          [ "${pkgs.alacritty-theme}/share/alacritty-theme/kanagawa_wave.toml" ]
          (builtins.readFile ../../config/alacritty/alacritty.toml);
    };
}
