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
        userUnit = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Run the door as this user's unit. Off where the system runs it (flake.modules.nixos.keel-door, my.keelDoor.system).";
        };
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

      config.systemd.user.services.keel-door = lib.mkIf cfg.userUnit {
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
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.keelDoor;
      sys = cfg.system;
      account = config.users.users.${cfg.user};
      socket = "${cfg.directory}/threads.sock";
    in
    {
      options.my.keelDoor = {
        user = lib.mkOption {
          type = lib.types.str;
          description = "The account that reads through the door (ebac's); only it may connect.";
        };
        directory = lib.mkOption {
          type = lib.types.str;
          default = "/run/kweb-ebac";
          readOnly = true;
        };
        system = {
          enable = lib.mkEnableOption "the door as a system unit under its own account, socket-activated, with its own client secret";
          uid = lib.mkOption {
            type = lib.types.int;
            default = 2110;
          };
          package = lib.mkOption {
            type = lib.types.package;
            default = pkgs.writers.writePython3Bin "keel-door" { } (builtins.readFile ./keel-door.py);
          };
          repos = lib.mkOption {
            type = lib.types.nonEmptyListOf (lib.types.strMatching "[A-Za-z0-9._-]+");
            description = "keel viewer ids (owner-name) whose threads and events the door forwards; every other repo gets 403.";
          };
          base = lib.mkOption {
            type = lib.types.str;
            default = "https://keel.kelliher.info";
          };
          clientId = lib.mkOption {
            type = lib.types.str;
            default = "ebac";
          };
          tokenUrl = lib.mkOption {
            type = lib.types.str;
            default = "https://auth.kelliher.info/api/oidc/token";
          };
          clientSecret = lib.mkOption {
            type = lib.types.str;
            default = "/etc/credstore.encrypted/keel-door-client-secret";
            description = "systemd credential sealed under the name client-secret (systemd-creds encrypt --name=client-secret).";
          };
        };
      };

      config = lib.mkMerge [
        (lib.mkIf (!sys.enable) {
          systemd.tmpfiles.rules = [
            "d ${cfg.directory} 0700 ${cfg.user} ${account.group} -"
          ];
        })
        (lib.mkIf sys.enable {
          systemd.tmpfiles.rules = [ "d ${cfg.directory} 0755 root root -" ];

          users.users.keel-door = {
            isSystemUser = true;
            uid = sys.uid;
            group = "keel-door";
          };
          users.groups.keel-door.gid = sys.uid;

          systemd.sockets.keel-door = {
            wantedBy = [ "sockets.target" ];
            listenStreams = [ socket ];
            socketConfig = {
              SocketUser = "keel-door";
              SocketGroup = "keel-door";
              SocketMode = "0600";
              DirectoryMode = "0755";
              RemoveOnStop = true;
              ExecStartPost = "${pkgs.acl}/bin/setfacl -m u:${cfg.user}:rw ${socket}";
            };
          };

          systemd.services.keel-door = {
            description = "keel door for ebac: read-only threads and events from ${sys.base} on ${socket}";
            requires = [ "keel-door.socket" ];
            after = [
              "keel-door.socket"
              "network-online.target"
            ];
            wants = [ "network-online.target" ];
            environment = {
              KEEL_DOOR_SOCKET = socket;
              KEEL_DOOR_BASE = sys.base;
              KEEL_DOOR_CLIENT_ID = sys.clientId;
              KEEL_DOOR_TOKEN_URL = sys.tokenUrl;
              KEEL_DOOR_REPOS = lib.concatStringsSep "," sys.repos;
            };
            serviceConfig = {
              ExecStart = lib.getExe sys.package;
              User = "keel-door";
              Group = "keel-door";
              LoadCredentialEncrypted = [ "client-secret:${sys.clientSecret}" ];
              Restart = "on-failure";
              RestartSec = 5;
              UMask = "0077";
              NoNewPrivileges = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
              PrivateDevices = true;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectKernelLogs = true;
              ProtectControlGroups = true;
              ProtectClock = true;
              ProtectHostname = true;
              ProtectProc = "invisible";
              ProcSubset = "pid";
              RestrictNamespaces = true;
              LockPersonality = true;
              RestrictRealtime = true;
              RestrictSUIDSGID = true;
              CapabilityBoundingSet = "";
              SystemCallArchitectures = "native";
              SystemCallFilter = [ "@system-service" "~@privileged @resources" ];
              RestrictAddressFamilies = [
                "AF_UNIX"
                "AF_INET"
                "AF_INET6"
              ];
              MemoryMax = "512M";
              LimitCORE = 0;
            };
          };
        })
      ];
    };
}
