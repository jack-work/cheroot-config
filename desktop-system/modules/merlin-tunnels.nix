{
  flake.modules.homeManager.merlin-tunnels =
    { lib, ... }:
    let
      followService = service: {
        Unit.PartOf = [ service ];
        Install.WantedBy = lib.mkForce [ service ];
      };
    in
    {
      systemd.user.services = {
        figaro-endpoint-tunnel = followService "figaro.service";
        figaro-forms-bridge-tunnel = followService "figaro-forms-bridge.service";
      };
    };
}
