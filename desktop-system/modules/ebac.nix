{ inputs, ... }:
{
  flake.modules.homeManager.ebac =
    { pkgs, ... }:
    {
      home.packages = [ inputs.ebac.packages.${pkgs.stdenv.hostPlatform.system}.ebac ];
    };
}
