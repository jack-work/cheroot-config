{
  flake.modules.homeManager.waybar =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.my.waybar) location;

      weatherEnv = lib.concatStrings (
        lib.optional (config.my.platform.os == "nixos")
          "PATH=${
            lib.makeBinPath [
              pkgs.bash
              pkgs.coreutils
              pkgs.curl
              pkgs.jq
            ]
          }:$PATH "
        ++ lib.optionals (location != null) [
          "WEATHER_LATITUDE=${toString location.latitude} "
          "WEATHER_LONGITUDE=${toString location.longitude} "
        ]
      );

      configNiri =
        builtins.replaceStrings
          [ "@MODULES_RIGHT@" "@WEATHER_ENV@" ]
          [
            (lib.concatMapStringsSep ", " (m: "\"${m}\"") config.my.waybar.modulesRight)
            weatherEnv
          ]
          (builtins.readFile ../../config/waybar/config-niri);
    in
    {
      options.my.waybar.modulesRight = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          "custom/weather"
          "custom/wifi"
          "custom/storage"
          "memory"
          "cpu"
          "wireplumber"
        ];
      };

      options.my.waybar.location = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.submodule {
            options = {
              latitude = lib.mkOption { type = lib.types.number; };
              longitude = lib.mkOption { type = lib.types.number; };
            };
          }
        );
        default = null;
      };

      options.my.waybar.extraStyle = lib.mkOption {
        type = lib.types.lines;
        default = "";
      };

      config = {
        my.preflight.binaries = [
          "waybar"
          "alacritty"
          "btop"
          "curl"
          "iwctl"
          "jq"
          "wiremix"
          "wpctl"
        ];

        home.packages = lib.optionals (config.my.platform.os == "nixos") (
          with pkgs;
          [
            waybar
            btop
            wiremix
            pavucontrol
          ]
        );

        systemd.user.services.waybar = {
          Unit = {
            Description = "Waybar (niri session)";
            Documentation = "https://github.com/Alexays/Waybar/wiki/";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
            Requisite = [ "graphical-session.target" ];
          };
          Service = {
            Type = "simple";
            ExecStart =
              (if config.my.platform.os == "nixos" then "${pkgs.waybar}/bin/waybar" else "waybar")
              + " -c %h/.config/waybar/config-niri -s %h/.config/waybar/style.css";
            ExecReload = "${pkgs.coreutils}/bin/kill -SIGUSR2 $MAINPID";
            Restart = "always";
            RestartSec = 1;
            StartLimitIntervalSec = 0;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        xdg.configFile = {
          "waybar/style.css".text =
            builtins.readFile ../../config/waybar/style.css + config.my.waybar.extraStyle;

          "waybar/modules".source = ../../config/waybar/modules;

          "waybar/config-niri".text = configNiri;
        }
        // lib.optionalAttrs (config.my.platform.os == "nixos") {
          "waybar/config".text = configNiri;
        };
      };
    };
}
