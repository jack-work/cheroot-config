{ lib, ... }:
{
  flake.modules.homeManager.wsl = {
    my.platform.os = lib.mkDefault "wsl";
  };
}
