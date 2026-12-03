{
  flake.modules.homeManager.merlin-unit-commands =
    { pkgs, ... }:
    {
      home.packages = [
        pkgs.bind.dnsutils
        pkgs.libnotify
      ];
    };
}
