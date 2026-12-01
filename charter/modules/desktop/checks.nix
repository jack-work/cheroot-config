{ inputs, config, ... }:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inherit (pkgs) lib;

      desktopHome =
        os: aspects:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            map (n: config.flake.modules.homeManager.${n}) (
              [
                "base"
                "platform"
                "preflight"
              ]
              ++ aspects
            )
            ++ [
              {
                home.username = "operator";
                home.homeDirectory = "/home/operator";
                my.platform.os = os;
              }
            ];
        }).config;

      nixHome = desktopHome "nixos" config.flake.lib.nixosDesktopAspects;
      archHome = desktopHome "arch" (config.flake.lib.guiAspects ++ [ "helium" ]);
      onepasswordHost =
        home:
        (builtins.fromJSON
          home.xdg.configFile."net.imput.helium/NativeMessagingHosts/com.1password.1password.json".text
        ).path;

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
              nixpkgs.config.allowUnfree = true;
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
        "brightnessctl"
        "nemo"
        "gnome-calculator"
        "qt5ct"
        "helium-browser"
        "vimix-kanagawa-cursors"
      ];
      nixHomeNames = map lib.getName nixHome.home.packages;
      archHomeNames = map lib.getName archHome.home.packages;
      missingPrograms = builtins.filter (p: !builtins.elem p nixHomeNames) wantedPrograms;
      nixCursors = lib.findFirst (
        p: lib.getName p == "vimix-kanagawa-cursors"
      ) null nixHome.home.packages;

      fontNames = map lib.getName desktopNixos.fonts.packages;
      systemNames = map lib.getName desktopNixos.environment.systemPackages;
      greeter = desktopNixos.services.greetd.settings.default_session.command;
    in
    {
      checks.charter-nixos-desktop =
        assert lib.assertMsg (
          archLeaks nixHome == [ ]
        ) "Arch paths rendered for a NixOS home: ${toString (archLeaks nixHome)}";
        assert lib.assertMsg (missingPrograms == [ ]) "NixOS home lacks: ${toString missingPrograms}";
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
        assert desktopNixos.services.greetd.enable;
        assert desktopNixos.services.pipewire.pulse.enable && desktopNixos.security.rtkit.enable;
        assert desktopNixos.services.tailscale.enable && builtins.elem "tailscale" systemNames;
        assert builtins.all (p: builtins.elem p systemNames) [
          "chromium"
          "firefox"
          "1password"
        ];
        assert desktopNixos.environment.etc."1password/custom_allowed_browsers".text == "helium\n";
        assert onepasswordHost nixHome == "/run/wrappers/bin/1Password-BrowserSupport";
        assert onepasswordHost archHome == "/opt/1Password/1Password-BrowserSupport";
        assert nixHome.systemd.user.services ? polkit-agent;
        pkgs.runCommand "charter-nixos-desktop" { } ''
          grep -qx '. /etc/profile' ${lib.last (lib.splitString " " greeter)}
          test -f ${nixCursors}/share/icons/vimix-kanagawa-cursors-lotus/cursors/left_ptr
          test -f ${nixCursors}/share/icons/vimix-kanagawa-cursors-lotus/index.theme
          echo ${lib.escapeShellArg (builtins.unsafeDiscardStringContext greeter)} > $out
        '';
    };
}
