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
  flake.wrapperModules.tmux = lib.modules.importApply ../wrappers/tmux.nix inputs;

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
              "tmux"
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
      wrapped = config.packages.tmux.outPath;
    in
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

      checks.charter-tmux =
        assert lib.assertMsg (builtins.all (
          os: builtins.elem wrapped (installed os { })
        ) oses) "every home installs the wrapped tmux";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem pkgs.tmux.outPath (installed os { })
        ) oses) "no home installs a second tmux next to the wrapper";
        assert lib.assertMsg (builtins.all (
          os:
          let
            home = homeConfig os { };
          in
          !(home.xdg.configFile ? "tmux/tmux.conf") && !(home.home.activation ? cloneTpm)
        ) oses) "no home links a tmux.conf or clones tpm: the wrapper carries both";
        assert lib.assertMsg (builtins.all (
          os: !builtins.elem wrapped (installed os { my.tmux.package = null; })
        ) oses) "my.tmux.package = null leaves tmux to the host";
        assert lib.assertMsg (builtins.all (
          os: builtins.elem pkgs.sesh.outPath (installed os { })
        ) oses) "sesh stays on the PATH of every shell, not only of tmux";
        pkgs.runCommand "charter-tmux" { } "touch $out";
    };

  flake.modules.nixos.tmux =
    { pkgs, ... }:
    {
      programs.tmux.enable = true;
      environment.systemPackages = [ pkgs.sesh ];
    };

  flake.modules.homeManager.tmux =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      options.my.tmux.package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = flake.lib.wrapApp "tmux" pkgs;
      };

      config.home.packages = lib.optional (config.my.tmux.package != null) config.my.tmux.package ++ [
        pkgs.sesh
      ];
    };
}
