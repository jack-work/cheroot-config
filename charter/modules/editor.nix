{ inputs, config, ... }:
let
  inherit (config.flake.lib) nixToolchain;
in
{
  flake.lib.nixToolchain =
    pkgs: with pkgs; [
      gcc
      gnumake
      tree-sitter
      nodejs
      python3
      cargo
      rustc
    ];

  perSystem =
    { pkgs, ... }:
    let
      inherit (pkgs) lib;
      homePackages =
        os:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: config.flake.modules.homeManager.${n}) [
              "base"
              "platform"
              "cli"
              "editor"
            ]
            ++ [
              {
                home.username = "operator";
                home.homeDirectory = "/home/operator";
                my.platform.os = os;
              }
            ];
        }).config.home.packages;
      fromNix = [
        pkgs.cargo
        pkgs.rustc
        pkgs.unzip
      ];
    in
    {
      checks.charter-toolchain =
        assert lib.assertMsg (builtins.all (os: builtins.all (p: builtins.elem p (homePackages os)) fromNix)
          [
            "nixos"
            "wsl"
          ]
        ) "cargo, rustc and unzip must come from Nix on nixos and wsl homes";
        assert lib.assertMsg (builtins.all (
          p: !builtins.elem p (homePackages "arch")
        ) fromNix) "an arch home must not shadow pacman and rustup with cargo, rustc or unzip";
        pkgs.runCommand "charter-toolchain" { } "touch $out";
    };

  flake.modules.nixos.editor = {
    programs.neovim = {
      enable = true;
      defaultEditor = true;
    };
  };

  flake.modules.homeManager.editor =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      options.my.editor = {
        nvimRepoUrl = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
        };
        nixosLanguageServers = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = with pkgs; [
            gopls
            pyright
            lua-language-server
            bash-language-server
          ];
        };
      };

      config = {
        home.packages =
          (with pkgs; [
            neovim
            mdformat
            stylua
            black
            sql-formatter
            nixd
            nixfmt-rfc-style
            statix
            deadnix
          ])
          ++ lib.optionals (config.my.platform.os != "arch") (nixToolchain pkgs)
          ++ lib.optionals (!config.my.platform.fhsMason) config.my.editor.nixosLanguageServers;

        home.activation.cloneNvim = lib.mkIf (config.my.editor.nvimRepoUrl != null) (
          lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            if [ ! -d "${config.home.homeDirectory}/.config/nvim/.git" ]; then
              run ${pkgs.git}/bin/git clone \
                ${lib.escapeShellArg config.my.editor.nvimRepoUrl} \
                "${config.home.homeDirectory}/.config/nvim"
            else
              echo "nvim config already a git repo; leaving it alone"
            fi
          ''
        );

        home.sessionVariables.NIX_PATH = "nixpkgs=${inputs.nixpkgs}";

        systemd.user.sessionVariables.NIX_PATH = "nixpkgs=${inputs.nixpkgs}";
      };
    };
}
