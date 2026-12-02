{ config, inputs, lib, ... }:
{
  flake.homeConfigurations = config.flake.lib.mkHost {
    user = "gluck";
    host = "gluck";
    extraAspects = [
      "desktop"
      "muse-code"
      "audio"
      "zig"
      "school-tools"
      "ebac"
      "helium"
      "greeter"
      "splash"
      "keel-sync"
      "keel"
      "captains-log"
      "heavy"
      "aria2"
      "figaro-forms-bridge"
      "rou2"
      "rou2-cli"
      "kingdom"
      "roster"
      "fleet-outfits"
      "keel-tasks"
      "figaro-door"
    ];

    settings = {
      my.platform.os = "arch";

      my.preflight.binaries = [ "/usr/lib/polkit-kde-authentication-agent-1" ];
      my.preflight.pacman = [ "polkit-kde-agent" ];

      my.figaro.package = null;
      my.hush.package = null;

      my.kingdom.mode = "apply";

      my.figaroFormsBridge = {
        tunnel = "spain";
        driftCommand = lib.getExe inputs.kingdom.packages.x86_64-linux.figaro-apply;
      };

      my.niri.extra = ''

        // ===== host: gluck (desktop) =====
        output "Dell Inc. DELL U2719D DDZQJS2" {
            mode "2560x1440@59.951"
            position x=0 y=0
        }
        output "Lenovo Group Limited LEN P27h-10 0x58314841" {
            mode "2560x1440@59.951"
            position x=0 y=1440
        }

        spawn-at-startup "/usr/lib/polkit-kde-authentication-agent-1"
      '';
    };
  };
}
