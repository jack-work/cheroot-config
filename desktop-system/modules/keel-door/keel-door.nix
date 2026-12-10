let
  mkKeelDoor = pkgs: pkgs.writers.writePython3Bin "keel-door" { } (builtins.readFile ./keel-door.py);
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.keel-door =
        pkgs.runCommand "keel-door"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            door = mkKeelDoor pkgs;
            fixtures = ../../tests/keel-door;
          }
          ''
            python3 "$fixtures/run.py" "$door/bin/keel-door" "$fixtures/cases.json"
            touch $out
          '';
    };

  flake.modules.homeManager.keel-door =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.keelDoor;
    in
    {
      options.my.keelDoor = {
        package = lib.mkOption {
          type = lib.types.package;
          default = mkKeelDoor pkgs;
        };
        repos = lib.mkOption {
          type = lib.types.nonEmptyListOf (lib.types.strMatching "[A-Za-z0-9._-]+");
          description = "keel viewer ids (owner-name) whose threads, events and doc revisions the door forwards; every other repo gets 403.";
        };
        socket = lib.mkOption {
          type = lib.types.str;
          default = "/run/kweb-ebac/threads.sock";
          description = "ebac's built-in keel door path. Its directory comes from the system (flake.modules.nixos.keel-door): a link into /run/user would dangle inside ebac's plugin sandbox, which masks the runtime dir.";
        };
        base = lib.mkOption {
          type = lib.types.str;
          default = "https://keel.kelliher.info";
        };
        tokenCommand = lib.mkOption {
          type = lib.types.str;
          default = "%h/go/bin/hush oauth get ebac";
          description = "Prints the bearer the door reads keel with; run per request, never stored.";
        };
        environment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
        };
      };

      config.systemd.user.services.keel-door = {
        Unit = {
          Description = "keel door for ebac: read-only threads, events and doc revisions from ${cfg.base} on ${cfg.socket}";
          After = [ "network-online.target" ];
        };
        Service = {
          ExecStart = lib.getExe cfg.package;
          Environment = [
            "KEEL_DOOR_SOCKET=${cfg.socket}"
            "KEEL_DOOR_BASE=${cfg.base}"
            "\"KEEL_DOOR_TOKEN_COMMAND=${cfg.tokenCommand}\""
            "KEEL_DOOR_REPOS=${lib.concatStringsSep "," cfg.repos}"
          ]
          ++ lib.mapAttrsToList (name: value: "${name}=${value}") cfg.environment;
          Restart = "on-failure";
          RestartSec = 5;
          UMask = "0077";
          NoNewPrivileges = true;
          LockPersonality = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
          RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6 AF_NETLINK";
        };
        Install.WantedBy = [ "default.target" ];
      };
    };

  flake.modules.nixos.keel-door =
    { config, lib, ... }:
    let
      cfg = config.my.keelDoor;
      account = config.users.users.${cfg.user};
    in
    {
      options.my.keelDoor = {
        user = lib.mkOption {
          type = lib.types.str;
          description = "The account whose user unit keel-door listens in the directory; only it may connect.";
        };
        directory = lib.mkOption {
          type = lib.types.str;
          default = "/run/kweb-ebac";
          readOnly = true;
        };
      };

      config.systemd.tmpfiles.rules = [
        "d ${cfg.directory} 0700 ${cfg.user} ${account.group} -"
      ];
    };
}
