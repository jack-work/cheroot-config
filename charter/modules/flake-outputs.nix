{
  perSystem =
    { config, pkgs, ... }:
    {
      packages.mako-term = pkgs.callPackage ../pkgs/mako-term.nix { tmux = config.packages.tmux; };
      packages.default = config.packages.mako-term;
      packages.helium-browser = pkgs.callPackage ../pkgs/helium-browser.nix { };
      packages.vimix-kanagawa-cursors = pkgs.callPackage ../pkgs/vimix-kanagawa-cursors.nix { };

      formatter = pkgs.nixfmt-tree;

      devShells.default = pkgs.mkShell {
        packages = [
          config.formatter
          pkgs.home-manager
          pkgs.shellcheck
        ];
      };
    };
}
