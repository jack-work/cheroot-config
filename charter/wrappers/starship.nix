{ wlib, ... }:
{
  imports = [ wlib.wrapperModules.starship ];

  settings = builtins.fromTOML (builtins.readFile ../config/starship/starship.toml);
}
