{
  flake.modules.homeManager.nixos-desktop =
    { pkgs, ... }:
    {
      my.platform = {
        desktopFromNix = true;
        toolchainFromNix = true;
        mediaFromNix = true;
      };

      systemd.user.services.polkit-agent = {
        Unit = {
          Description = "Desktop authorization agent";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
          Restart = "on-failure";
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
    };
}
