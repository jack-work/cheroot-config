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
      homeConfig =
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
                my.editor.nvimRepoUrl = "https://example.invalid/nvim";
              }
            ];
        }).config;
      homePackages = os: (homeConfig os).home.packages;
      editorOn = os: (homeConfig os).my.editor.package.outPath;
      wrappedNvim = (inputs.nvim-gluck.lib.wrap pkgs).outPath;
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

      checks.charter-editor =
        assert lib.assertMsg (editorOn "nixos" == wrappedNvim) "a nixos home runs the wrapped nvim-gluck";
        assert lib.assertMsg (builtins.elem wrappedNvim (
          map (p: p.outPath) (homePackages "nixos")
        )) "the wrapped nvim-gluck is installed on a nixos home";
        assert lib.assertMsg (builtins.all (os: editorOn os == pkgs.neovim.outPath) [
          "arch"
          "wsl"
        ]) "arch and wsl homes keep plain neovim and ~/.config/nvim";
        assert lib.assertMsg (
          !((homeConfig "nixos").home.activation ? cloneNvim)
        ) "a nixos home never clones ~/.config/nvim: the wrapped nvim does not read it";
        assert lib.assertMsg (builtins.all
          (os: builtins.elem "linkGeneration" (homeConfig os).home.activation.cloneNvim.after)
          [
            "arch"
            "wsl"
          ]
        ) "the nvim clone runs after linking, so an offline activation still links";
        pkgs.runCommand "charter-editor" { } "touch $out";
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
        package = lib.mkOption {
          type = lib.types.package;
          default = if config.my.platform.os == "nixos" then inputs.nvim-gluck.lib.wrap pkgs else pkgs.neovim;
        };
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
        home.packages = [
          config.my.editor.package
        ]
        ++ (with pkgs; [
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

        home.activation.cloneNvim =
          lib.mkIf (config.my.editor.nvimRepoUrl != null && config.my.platform.os != "nixos")
            (
              lib.hm.dag.entryAfter [ "linkGeneration" ] ''
                if [ ! -d "${config.home.homeDirectory}/.config/nvim/.git" ]; then
                  if ! run ${pkgs.git}/bin/git clone \
                    ${lib.escapeShellArg config.my.editor.nvimRepoUrl} \
                    "${config.home.homeDirectory}/.config/nvim"; then
                    warnEcho "nvim config not cloned (offline?); the next activation tries again"
                  fi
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
