{ lib, pkgs, hm }:
let
  readToml = path: builtins.fromTOML (builtins.readFile path);
  policy = readToml hm.xdg.configFile."figaro/policy.toml".source;
  outfit = readToml hm.xdg.configFile."figaro/outfits/decide/handsfree-decide.toml".source;
  role = "handsfree-decide";
  bindsOf = name: builtins.filter (b: b.role == name) policy.bind;
  principalsOf = name: lib.concatMap (b: b.principals) (bindsOf name);
  decides = p: lib.hasPrefix "decide:" p || lib.hasPrefix "*:" p;
  decidingRoles = builtins.attrNames (
    lib.filterAttrs (_: r: builtins.any decides (r.permissions or [ ] ++ r.grants or [ ])) policy.roles
  );
  failures =
    lib.optional (lib.sort lib.lessThan decidingRoles != [ "owner" ])
      "only owner may permit decide, found ${builtins.toJSON decidingRoles}"
    ++ lib.optional (principalsOf "owner" != [ "user:1000" "user:admin@auth.kelliher.info" ])
      "owner must bind Gluck's two names and nobody else, found ${builtins.toJSON (principalsOf "owner")}"
    ++ lib.optional (outfit != {
      system = {
        tools = [ ];
        decide = {
          provider = "rou2";
          model = "explabs/jev-1.14.0";
        };
      };
    }) "outfit ${role} must hold no tools and only system.decide (rou2, explabs/jev-1.14.0), found ${builtins.toJSON outfit}";
in
if failures != [ ] then
  throw "merlin-figaro-grants:\n  ${lib.concatStringsSep "\n  " failures}"
else
  pkgs.runCommand "merlin-figaro-grants" { } ''
    echo "merlin-figaro-grants: Gluck alone is owner, at the terminal and through the gateway; the outfit ${role} holds no tools" > $out
  ''
