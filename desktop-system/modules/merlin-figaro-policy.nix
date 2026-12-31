let
  scope = "auth.kelliher.info";
  handsfreeOutfit = "handsfree-decide";
  policy = {
    roles = {
      owner.permissions = [ "*:*" ];
      quality-explore.permissions = [
        "list:*"
      ]
      ++ map (verb: "${verb}:lineage:12bc82384c33df3204219beec157c84a") [
        "read"
        "listen"
        "send"
        "fork"
        "set"
      ]
      ++ [ "use:sandbox:local" ];
    };
    bind = [
      {
        role = "owner";
        principals = [
          "user:1000"
          "user:admin@${scope}"
        ];
      }
      {
        role = "quality-explore";
        principals = [ "service:quality-explore@troupe:kelliher" ];
      }
    ];
  };
in
{
  flake.modules.homeManager.merlin-figaro-policy =
    { pkgs, ... }:
    {
      xdg.configFile."figaro/policy.toml".source =
        (pkgs.formats.toml { }).generate "figaro-policy.toml" policy;

      my.figaro.outfits."decide/${handsfreeOutfit}".system = {
        tools = [ ];
        decide = {
          provider = "rou2";
          model = "explabs/jev-1.14.0";
        };
      };
    };
}
