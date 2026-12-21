{
  flake.modules.nixos.merlin-io-accounting = {
    systemd.user.settings.Manager.DefaultIOAccounting = "yes";
  };
}
