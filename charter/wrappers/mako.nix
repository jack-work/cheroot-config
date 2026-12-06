{ wlib, ... }:
{
  imports = [ wlib.wrapperModules.mako ];

  "--config".content = builtins.readFile ../config/mako/config;
}
