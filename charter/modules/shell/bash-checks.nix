{
  perSystem =
    { pkgs, ... }:
    {
      checks.bash-figaro-prompt =
        pkgs.runCommand "charter-bash-figaro-prompt"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.jq
            ];
          }
          ''
            bash ${../../tests/figaro-prompt.sh} ${../../config/figaro/prompt.bash}
            touch $out
          '';
    };
}
