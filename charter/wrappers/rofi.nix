{ lib, wlib, ... }:
{
  imports = [ wlib.wrapperModules.rofi ];

  "config.rasi".content = lib.mkForce (
    builtins.replaceStrings [ ''@theme "kanagawa"'' ] [ ''@theme "${../config/rofi/kanagawa.rasi}"'' ] (
      builtins.readFile ../config/rofi/config.rasi
    )
  );
}
