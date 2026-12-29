{ inputs, ... }:
{
  flake.modules.homeManager.figaro-credo.xdg.configFile."figaro/credo.md" = {
    source = "${inputs.figaro-credo}/credo.md";
    force = true;
  };
}
