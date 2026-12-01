{ config, ... }:
{
  flake.modules.homeManager.bash =
    { lib, pkgs, ... }:
    let
      carapaceInit = pkgs.runCommand "carapace-init.bash" { } ''
        HOME=$TMPDIR ${lib.getExe pkgs.carapace} _carapace bash | grep -v '^export PATH=' > $out
      '';
    in
    {
      home.file =
        config.flake.lib.linkDir ../../config/bash/env.d ".bashrc.d/env"
        // config.flake.lib.linkDir ../../config/bash/bashrc.d ".bashrc.d";

      home.packages = [ pkgs.carapace ];

      programs.bash = {
        bashrcExtra = ''
          for rc in "$HOME"/.bashrc.d/env/*.sh; do
            [ -r "$rc" ] && . "$rc"
          done
          unset rc
        '';

        initExtra = lib.mkMerge [
          (lib.mkOrder 150 ''
            . ${carapaceInit}
          '')
          (lib.mkOrder 1600 ''
            for rc in "$HOME"/.bashrc.d/*.sh; do
              [ -r "$rc" ] && . "$rc"
            done
            unset rc
          '')
        ];
      };

      programs.fzf.enableBashIntegration = true;
    };
}
