pkgs:
let
  source = builtins.readFile ../config/alacritty/alacritty.toml;
  placeholders = {
    "@KANAGAWA@" = "${pkgs.alacritty-theme}/share/alacritty-theme/kanagawa_wave.toml";
  };
  fill = builtins.replaceStrings (builtins.attrNames placeholders) (builtins.attrValues placeholders);
  fillValue =
    value:
    if builtins.isString value then
      fill value
    else if builtins.isList value then
      map fillValue value
    else if builtins.isAttrs value then
      builtins.mapAttrs (_: fillValue) value
    else
      value;
in
{
  text = fill source;
  settings = fillValue (builtins.fromTOML source);
}
