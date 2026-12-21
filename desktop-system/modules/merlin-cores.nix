{
  flake.modules.nixos.merlin-cores = {
    systemd.user.settings.Manager.DefaultLimitCORE = "0";
    systemd.coredump.settings.Coredump = {
      ProcessSizeMax = "1G";
      ExternalSizeMax = "1G";
      MaxUse = "4G";
    };
    systemd.services.nix-daemon.serviceConfig.LimitCORE = 0;
  };
}
