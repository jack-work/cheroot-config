{
  inputs,
  config,
  lib,
  ...
}:
let
  flake = config.flake;
in
{
  flake.wrapperModules.starship = ../wrappers/starship.nix;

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
              "prompt"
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
      wrapped = config.packages.starship.outPath;
    in
    {
      checks.starship-wrapper-prompts-from-the-store =
        pkgs.runCommand "charter-starship-wrapper"
          {
            nativeBuildInputs = [
              config.packages.starship
              pkgs.bash
              pkgs.coreutils
              pkgs.git
              pkgs.gnugrep
              pkgs.yq
            ];
          }
          ''
            bash ${../tests/starship-wrapper.sh} ${config.packages.starship} ${../config/starship/starship.toml} | tee $out
            grep -qx ok $out
          '';

      checks.charter-starship =
        assert lib.assertMsg (builtins.all (
          os: builtins.elem wrapped (installed os { })
        ) oses) "every home installs the wrapped starship";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem pkgs.starship.outPath (installed os { })
        ) oses) "no home installs a second starship next to the wrapper";
        assert lib.assertMsg (builtins.all
          (
            os:
            let
              home = homeConfig os { };
            in
            !(home.xdg.configFile ? "starship.toml") && !home.programs.starship.enable
          )
          oses
        ) "no home links a starship.toml or enables programs.starship: the wrapper carries the config";
        assert lib.assertMsg (builtins.all (
          os:
          let
            init = (homeConfig os { }).programs.bash.initExtra;
          in
          lib.hasInfix ''eval "$(starship init bash --print-full-init)"'' init
          && !lib.hasInfix "/nix/store" init
        ) oses) "the bash init calls starship from PATH, so it gets the wrapper";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem wrapped (installed os { my.starship.package = null; })
        ) oses) "my.starship.package = null leaves starship to the host";
        pkgs.runCommand "charter-starship" { } "touch $out";
    };

  flake.modules.nixos.prompt = {
    programs.starship.enable = true;
  };

  flake.modules.homeManager.prompt =
    { pkgs, config, ... }:
    {
      options.my.starship.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = flake.lib.wrapApp "starship" pkgs;
      };

      config = {
        home.packages = lib.optional (config.my.starship.package != null) config.my.starship.package;

        programs.bash.initExtra = lib.mkOrder 1900 ''
          if [[ $TERM != "dumb" ]]; then
            eval "$(starship init bash --print-full-init)"
          fi
        '';
      };
    };
}
