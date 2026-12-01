{ inputs, config, ... }:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inherit (pkgs) lib;

      desktopHome =
        desktopFromNix:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: config.flake.modules.homeManager.${n}) (
              [
                "base"
                "platform"
                "preflight"
                "helium"
              ]
              ++ config.flake.lib.guiAspects
            )
            ++ [
              {
                home.username = "operator";
                home.homeDirectory = "/home/operator";
                my.platform.desktopFromNix = desktopFromNix;
              }
            ];
        }).config;

      nixHome = desktopHome true;
      archHome = desktopHome false;

      desktopNixos =
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.modules.nixos.system-desktop
            {
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
              system.stateVersion = "26.11";
              services.greetd.enable = true;
            }
          ];
        }).config;

      archPath =
        s:
        builtins.any (
          l:
          builtins.match ".*/usr/(bin|lib|share)([/:\"' ].*|$)" l != null
          || builtins.match "(.*[\"' =:])?/bin([/:\"' ].*|$)" l != null
        ) (lib.splitString "\n" s);

      renderedText =
        home:
        lib.mapAttrsToList (n: f: {
          name = "xdg.configFile.${n}";
          text = f.text;
        }) (lib.filterAttrs (_: f: f.text != null) home.xdg.configFile)
        ++ lib.mapAttrsToList (n: a: {
          name = "home.activation.${n}";
          text = a.data;
        }) home.home.activation
        ++ lib.concatLists (
          lib.mapAttrsToList (
            n: u:
            map (k: {
              name = "systemd.user.services.${n}.Service.${k}";
              text = lib.concatStringsSep " " (lib.toList u.Service.${k});
            }) (builtins.filter (k: lib.hasPrefix "Exec" k) (builtins.attrNames (u.Service or { })))
          ) home.systemd.user.services
        );

      archLeaks = home: map (t: t.name) (builtins.filter (t: archPath t.text) (renderedText home));

      wantedPrograms = [
        "xwayland-satellite"
        "wl-clipboard"
        "grim"
        "slurp"
        "swappy"
        "playerctl"
        "wiremix"
        "btop"
        "pavucontrol"
        "xdg-utils"
      ];
      nixHomeNames = map lib.getName nixHome.home.packages;
      archHomeNames = map lib.getName archHome.home.packages;
      missingPrograms = builtins.filter (p: !builtins.elem p nixHomeNames) wantedPrograms;

      fontNames = map lib.getName desktopNixos.fonts.packages;
      greeter = desktopNixos.services.greetd.settings.default_session.command;
    in
    {
      checks.charter-nixos-desktop =
        assert lib.assertMsg (
          archLeaks nixHome == [ ]
        ) "Arch paths rendered for a desktopFromNix home: ${toString (archLeaks nixHome)}";
        assert lib.assertMsg (
          missingPrograms == [ ]
        ) "desktopFromNix home lacks: ${toString missingPrograms}";
        assert
          nixHome.xdg.configFile."waybar/config".text == nixHome.xdg.configFile."waybar/config-niri".text;
        assert !(archHome.xdg.configFile ? "waybar/config");
        assert nixHome.xdg.configFile."niri/config.kdl".force;
        assert
          lib.toList archHome.systemd.user.services.waybar.Service.ExecStart == [
            "waybar -c %h/.config/waybar/config-niri -s %h/.config/waybar/style.css"
          ];
        assert builtins.all (p: !builtins.elem p archHomeNames) wantedPrograms;
        assert desktopNixos.fonts.fontconfig.enable;
        assert builtins.all (f: builtins.any (lib.hasInfix f) fontNames) [
          "go-mono"
          "monaspace"
          "sarasa-gothic"
        ];
        assert lib.hasInfix "--cmd /nix/store/" greeter && lib.hasSuffix "/bin/niri-login-session" greeter;
        pkgs.runCommand "charter-nixos-desktop" { } ''
          grep -qx '. /etc/profile' ${lib.last (lib.splitString " " greeter)}
          echo ${lib.escapeShellArg (builtins.unsafeDiscardStringContext greeter)} > $out
        '';
    };
}
