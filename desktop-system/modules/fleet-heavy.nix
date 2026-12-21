let
  mkHeavy = pkgs: pkgs.writeShellScriptBin "heavy" (builtins.readFile ./fleet-heavy/heavy.bash);
in
{
  flake.modules.homeManager.fleet-heavy =
    { pkgs, ... }:
    let
      heavy = mkHeavy pkgs;
    in
    {
      home.packages = [ heavy ];
      home.file.".local/share/king-of-spain/heavy".source = "${heavy}/bin/heavy";
    };

}
