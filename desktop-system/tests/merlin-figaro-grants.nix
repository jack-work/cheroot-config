{ lib, pkgs, hm }:
let
  readToml = path: builtins.fromTOML (builtins.readFile path);
  policy = readToml hm.xdg.configFile."figaro/policy.toml".source;
  outfit = readToml hm.xdg.configFile."figaro/outfits/decide/handsfree-decide.toml".source;
  devGateway = "service:figaro-gateway-dev@auth.kelliher.info";
  role = "handsfree-decide";
  bindsOf = name: builtins.filter (b: b.role == name) policy.bind;
  principalsOf = name: lib.concatMap (b: b.principals) (bindsOf name);
  decides = p: lib.hasPrefix "decide:" p || lib.hasPrefix "*:" p;
  decidingRoles = builtins.attrNames (
    lib.filterAttrs (_: r: builtins.any decides (r.permissions or [ ] ++ r.grants or [ ])) policy.roles
  );
  failures =
    lib.optional (policy.roles.${role} != { permissions = [ "decide:outfit:${role}" ]; })
      "role ${role} must permit decide:outfit:${role} and nothing else, found ${builtins.toJSON policy.roles.${role}}"
    ++ lib.optional (principalsOf role != [ devGateway ])
      "role ${role} must bind ${devGateway} alone, found ${builtins.toJSON (principalsOf role)}"
    ++ lib.optional (lib.sort lib.lessThan decidingRoles != [ role "owner" ])
      "only owner and ${role} may permit decide, found ${builtins.toJSON decidingRoles}"
    ++ lib.optional (principalsOf "owner" != [ "user:1000" ])
      "owner must bind user:1000 alone, found ${builtins.toJSON (principalsOf "owner")}"
    ++ lib.optional (outfit != {
      system = {
        tools = [ ];
        decide = {
          provider = "rou2";
          model = "explabs/jev-latest";
        };
      };
    }) "outfit ${role} must hold no tools and only system.decide (rou2, explabs/jev-latest), found ${builtins.toJSON outfit}";
in
if failures != [ ] then
  throw "merlin-figaro-grants:\n  ${lib.concatStringsSep "\n  " failures}"
else
  pkgs.runCommand "merlin-figaro-grants" { } ''
    echo "merlin-figaro-grants: ${role} permits decide:outfit:${role} for ${devGateway} only; the outfit holds no tools" > $out
  ''
