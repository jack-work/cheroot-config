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

  perSystem =
    { pkgs, ... }:
    {
      checks.fleet-heavy-wrapper =
        pkgs.runCommand "fleet-heavy-wrapper"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.util-linux
              pkgs.procps
              pkgs.gawk
              pkgs.gnugrep
            ];
          }
          ''
            bash ${../tests/fleet-heavy-wrapper.sh} ${mkHeavy pkgs}/bin/heavy ${../tests/fleet-heavy-wrapper/env.tsv} > $out || { cat $out; exit 1; }
          '';
    };
}
