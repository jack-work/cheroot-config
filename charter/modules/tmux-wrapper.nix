{
  inputs,
  config,
  lib,
  ...
}:
{
  flake.wrapperModules.tmux = lib.modules.importApply ../wrappers/tmux.nix inputs;

  perSystem =
    { pkgs, config, ... }:
    {
      checks.tmux-wrapper-starts-from-the-store =
        pkgs.runCommand "charter-tmux-wrapper"
          {
            nativeBuildInputs = [
              config.packages.tmux
              pkgs.bash
              pkgs.coreutils
              pkgs.findutils
              pkgs.gawk
              pkgs.gnugrep
              pkgs.gnused
              pkgs.hostname
              pkgs.procps
            ];
          }
          ''
            bash ${../tests/tmux-wrapper.sh} ${config.packages.tmux}/tmux.conf | tee $out
            grep -qx ok $out
          '';
    };
}
