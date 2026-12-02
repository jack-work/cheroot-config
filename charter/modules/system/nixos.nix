{
  flake.modules.nixos.system-base =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        git
        vim
        wget
        pciutils
        usbutils
      ];
    };

  flake.modules.nixos.system-desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      niriLoginSession = pkgs.writeShellScriptBin "niri-login-session" ''
        . /etc/profile
        export PATH="$HOME/.nix-profile/bin''${PATH:+:$PATH}"
        export XCURSOR_PATH="$HOME/.nix-profile/share/icons''${XCURSOR_PATH:+:$XCURSOR_PATH}"
        exec ${config.programs.niri.package}/bin/niri-session "$@"
      '';
    in
    {
      programs.niri.enable = true;
      hardware.graphics.enable = true;
      security.polkit.enable = true;
      security.rtkit.enable = true;

      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;
        pulse.enable = true;
      };

      fonts.fontconfig.enable = true;
      fonts.packages = with pkgs; [
        nerd-fonts.go-mono
        nerd-fonts.monaspace
        sarasa-gothic
      ];

      services.greetd = {
        enable = lib.mkDefault true;
        settings.default_session.command = lib.mkDefault "${lib.getExe pkgs.tuigreet} --time --remember --cmd ${lib.getExe niriLoginSession}";
      };

      services.tailscale.enable = true;

      programs.firefox.enable = lib.mkDefault true;
      programs._1password-gui.enable = lib.mkDefault true;
      environment.etc."1password/custom_allowed_browsers" =
        lib.mkIf config.programs._1password-gui.enable
          {
            text = ''
              helium
            '';
            mode = "0755";
          };

      environment.systemPackages = with pkgs; [
        niriLoginSession
        chromium
        curl
        alsa-utils
        pulseaudio
      ];
    };
}
