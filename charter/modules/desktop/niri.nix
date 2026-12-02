{
  flake.modules.homeManager.niri =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cursorTheme = "vimix-kanagawa-cursors-lotus";
      onNixos = config.my.platform.os == "nixos";
      wallpaperLauncher = pkgs.callPackage ../../pkgs/niri-wallpaper.nix (
        {
          wallpapers = {
            landscape = config.my.wallpaper;
            portrait = config.my.wallpaperPortrait;
          };
        }
        // lib.optionalAttrs onNixos {
          swaybgCommand = lib.getExe pkgs.swaybg;
          jqCommand = lib.getExe pkgs.jq;
        }
      );
    in
    {
      options.my.niri.extra = lib.mkOption {
        type = lib.types.lines;
        default = "";
      };

      options.my.niri.inputExtra = lib.mkOption {
        type = lib.types.lines;
        default = "";
      };

      options.my.niri.bindsExtra = lib.mkOption {
        type = lib.types.lines;
        default = "";
      };

      options.my.wallpaper = lib.mkOption {
        type = lib.types.path;
        default = ../../wallpaper.jpg;
        description = "Wallpaper for landscape outputs, and for any output whose shape has no wallpaper of its own.";
      };

      options.my.wallpaperPortrait = lib.mkOption {
        type = lib.types.path;
        default = ../../wallpaper-portrait.jpg;
        description = "Wallpaper for outputs taller than wide after their transform.";
      };

      config = {
        my.preflight.binaries = [
          "xwayland-satellite"
          "swaybg"
          "jq"
          "mako"
          "makoctl"
          "niri"
          "systemctl"
          "dbus-update-activation-environment"
        ];

        my.preflight.optional = [
          "alacritty"
          "rofi"
          "grim"
          "slurp"
          "swappy"
          "wl-paste"
          "playerctl"
          "pactl"
          "amixer"
          "nemo"
          "gnome-calculator"
          "bunx"
          "helium-browser"
        ];

        home.packages = lib.optionals onNixos (
          with pkgs;
          [
            niri
            swaybg
            xwayland-satellite
            wl-clipboard
            grim
            slurp
            swappy
            playerctl
            brightnessctl
            nemo
            gnome-calculator
            (callPackage ../../pkgs/vimix-kanagawa-cursors.nix { })
          ]
        );

        my.preflight.pacman = [ "vimix-kanagawa-cursors" ];

        home.file.".icons/default/index.theme".text = ''
          [Icon Theme]
          Inherits=${cursorTheme}
        '';

        dconf.settings."org/gnome/desktop/interface" = {
          cursor-theme = cursorTheme;
          cursor-size = 16;
        };

        xdg.configFile."niri/config.kdl" = {
          force = true;
          text =
            builtins.replaceStrings
              [ "@HOME@" "@WALLPAPER_LAUNCHER@" "@INPUT_EXTRA@" "@BINDS_EXTRA@" "@CURSOR_THEME@" ]
              [
                config.home.homeDirectory
                (lib.getExe wallpaperLauncher)
                config.my.niri.inputExtra
                config.my.niri.bindsExtra
                cursorTheme
              ]
              (builtins.readFile ../../config/niri/config.kdl)
            + config.my.niri.extra;
        };

        home.activation.validateNiri = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
          if command -v niri >/dev/null 2>&1; then
            if niri validate -c "${config.home.homeDirectory}/.config/niri/config.kdl" >/dev/null 2>&1; then
              echo "niri config: VALID"
            else
              echo "WARNING: niri config FAILED validation:"
              niri validate -c "${config.home.homeDirectory}/.config/niri/config.kdl" 2>&1 | head -20 || true
            fi
          fi
        '';
      };
    };
}
