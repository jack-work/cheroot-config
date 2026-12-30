{
  flake.modules.nixos.merlin-earlyoom = {
    services.earlyoom = {
      enable = true;
      freeMemThreshold = 5;
      freeMemKillThreshold = 3;
      extraArgs = [
        "--avoid"
        "^(niri|Xwayland|figaro)$"
      ];
    };
  };
}
