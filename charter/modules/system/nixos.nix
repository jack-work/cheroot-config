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
        exec ${config.programs.niri.package}/bin/niri-session "$@"
      '';
    in
    {
      programs.niri.enable = true;
      hardware.graphics.enable = true;
      security.polkit.enable = true;

      fonts.fontconfig.enable = true;
      fonts.packages = with pkgs; [
        nerd-fonts.go-mono
        nerd-fonts.monaspace
        sarasa-gothic
      ];

      environment.systemPackages = [ niriLoginSession ];

      services.greetd.settings.default_session = lib.mkIf config.services.greetd.enable {
        command = lib.mkDefault "${lib.getExe pkgs.tuigreet} --time --remember --cmd ${lib.getExe niriLoginSession}";
      };
    };
}
