{ config, ... }:
{
  flake.modules.homeManager.bash =
    { lib, ... }:
    {
      home.file =
        config.flake.lib.linkDir ../../config/bash/env.d ".bashrc.d/env"
        // config.flake.lib.linkDir ../../config/bash/bashrc.d ".bashrc.d";

      programs.bash = {
        initExtra = lib.mkOrder 1600 ''
          for rc in "$HOME"/.bashrc.d/*.sh; do
            [ -r "$rc" ] && . "$rc"
          done
          unset rc
        '';

        bashrcExtra = ''
          for rc in "$HOME"/.bashrc.d/env/*.sh; do
            [ -r "$rc" ] && . "$rc"
          done
          unset rc

          bind '"\e[A": history-search-backward' 2>/dev/null
          bind '"\e[B": history-search-forward'  2>/dev/null
          bind 'set completion-ignore-case on'   2>/dev/null
          bind 'set show-all-if-ambiguous on'    2>/dev/null
        '';
      };

      programs.fzf.enableBashIntegration = true;
    };
}
