{
  inputs,
  config,
  lib,
  ...
}:
let
  flake = config.flake;
  cliPackages =
    pkgs: with pkgs; [
      ripgrep
      fd
      jq
      eza
      bat
      gitui
      lazygit
      yazi
      tree
      gh
    ];
in
{
  flake.wrapperModules.direnv = ../wrappers/direnv.nix;

  perSystem =
    { config, pkgs, ... }:
    let
      homeConfig =
        os: extra:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: flake.modules.homeManager.${n}) [
              "base"
              "platform"
              "cli"
            ]
            ++ [
              {
                home.username = "operator";
                home.homeDirectory = "/home/operator";
                my.platform.os = os;
              }
              extra
            ];
        }).config;
      oses = [
        "nixos"
        "arch"
        "wsl"
      ];
      installed = os: extra: map (p: p.outPath) (homeConfig os extra).home.packages;
      wrapped = config.packages.direnv.outPath;
    in
    {
      checks.direnv-wrapper-loads-nix-direnv =
        pkgs.runCommand "charter-direnv-wrapper"
          {
            nativeBuildInputs = [
              config.packages.direnv
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
            ];
          }
          ''
            bash ${../tests/direnv-wrapper.sh} ${config.packages.direnv} | tee $out
            grep -qx ok $out
          '';

      checks.charter-direnv =
        assert lib.assertMsg (builtins.all (
          os: builtins.elem wrapped (installed os { })
        ) oses) "every home installs the wrapped direnv";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem pkgs.direnv.outPath (installed os { })
        ) oses) "no home installs a second direnv next to the wrapper";
        assert lib.assertMsg (builtins.all (
          os:
          let
            home = homeConfig os { };
          in
          !home.programs.direnv.enable && !(home.xdg.configFile ? "direnv/lib/hm-nix-direnv.sh")
        ) oses) "no home enables programs.direnv or links a nix-direnv lib: the wrapper carries them";
        assert lib.assertMsg (builtins.all (
          os:
          let
            init = (homeConfig os { }).programs.bash.initExtra;
          in
          lib.hasInfix ''eval "$(direnv hook bash)"'' init
          && lib.hasInfix (builtins.unsafeDiscardStringContext "export DIRENV_CONFIG=${config.packages.direnv.passthru.DIRENV_CONFIG}") init
          && !lib.hasInfix (builtins.unsafeDiscardStringContext "${pkgs.direnv}") init
        ) oses) "the bash hook calls direnv from PATH, with the wrapper's config exported for it";
        assert lib.assertMsg (builtins.all (
          os:
          let
            init = (homeConfig os { my.direnv.package = null; }).programs.bash.initExtra;
          in
          !builtins.elem wrapped (installed os { my.direnv.package = null; })
          && lib.hasInfix ''eval "$(direnv hook bash)"'' init
          && !lib.hasInfix "DIRENV_CONFIG" init
        ) oses) "my.direnv.package = null leaves direnv and its config to the host";
        pkgs.runCommand "charter-direnv" { } "touch $out";
    };

  flake.modules.nixos.cli =
    { pkgs, ... }:
    {
      environment.systemPackages = cliPackages pkgs;
    };

  flake.modules.homeManager.cli =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      options.my.direnv.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = flake.lib.wrapApp "direnv" pkgs;
      };

      config = {
        home.packages =
          cliPackages pkgs
          ++ lib.optionals (config.my.platform.os != "arch") [ pkgs.unzip ]
          ++ lib.optional (config.my.direnv.package != null) config.my.direnv.package;

        programs.fzf = {
          enable = true;
          enableBashIntegration = true;
        };

        programs.zoxide = {
          enable = true;
          enableBashIntegration = true;
        };

        programs.bash.initExtra = lib.mkAfter ''
          ${
            lib.optionalString (config.my.direnv.package != null) ''
              export DIRENV_CONFIG=${config.my.direnv.package.passthru.DIRENV_CONFIG}
            ''
          }eval "$(direnv hook bash)"
        '';
      };
    };
}
