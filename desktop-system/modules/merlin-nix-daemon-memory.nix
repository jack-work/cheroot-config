{
  flake.modules.nixos.merlin-nix-daemon-memory = {
    systemd.services.nix-daemon.serviceConfig = {
      MemoryMax = "8G";
      OOMPolicy = "continue";
    };
  };
}
