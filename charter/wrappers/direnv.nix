{
  config,
  lib,
  wlib,
  ...
}:
{
  imports = [ wlib.wrapperModules.direnv ];

  nix-direnv.enable = true;
  warnIfLegacyVersion = false;

  env.DIRENV_CONFIG = lib.mkDefault "${placeholder "out"}/${config.configDirname}";
}
