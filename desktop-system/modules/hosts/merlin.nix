{ inputs, config, ... }:
let
  homeModules = config.flake.modules.homeManager;
  keelDoorRepos = [
    "jack-cs7641-notes"
    "jack-scratch"
    "jack-captains-log-entries"
    "boxes-cs7641-notes"
    "jack-figaro"
    "jack-zanni"
    "jack-hush"
    "jack-kingdom"
    "jack-cheroot-config"
  ];

  merlinHome =
    { lib, pkgs, ... }:
    let
      fleetPath = lib.concatStringsSep ":" [
        "%h/.local/state/hush/bin"
        "%h/.nix-profile/bin"
        "%h/.local/bin"
        "%h/.cargo/bin"
        "%h/.bun/bin"
        "%h/go/bin"
        "/run/wrappers/bin"
        "/nix/var/nix/profiles/default/bin"
        "/run/current-system/sw/bin"
      ];
    in
    {
      imports = map (name: homeModules.${name}) [
        "hush"
        "muse-code"
        "audio"
        "zig"
        "ebac"
        "keel-door"
        "keel-sync"
        "keel"
        "captains-log"
        "heavy"
        "fleet-heavy"
        "aria2"
        "figaro-forms-bridge"
        "order-answer"
        "notify-reader"
        "rou2"
        "rou2-cli"
        "fleet-outfits"
        "merlin-figaro-policy"
        "figaro-endpoint"
        "figaro-approvals"
        "home-backup"
        "dad-net"
        "figaro-credo"
        "kingdom"
        "roster"
        "ayugram"
        "merlin-cli-tools"
        "merlin-unit-commands"
        "merlin-tunnels"
        "figscope"
        "fleet-limits"
        "mail-watch"
        "spain-alarm-watch"
        "deploy-grant-ring"
      ] ++ [ "${inputs.merlin-figaro}/nix/hm-module.nix" ];
      disabledModules = lib.optional (
        inputs.charter.inputs.figaro.outPath != inputs.merlin-figaro.outPath
      ) "${inputs.charter.inputs.figaro}/nix/hm-module.nix";
      home.uid = 1000;
      nix.package = pkgs.nix;
      i18n.glibcLocales = pkgs.glibcLocales.override {
        allLocales = false;
        locales = [
          "C.UTF-8/UTF-8"
          "en_US.UTF-8/UTF-8"
        ];
      };
      home.packages = [ inputs.august.packages.${pkgs.stdenv.hostPlatform.system}.august ];
      xdg.configFile."figaro/skills/august".source = "${inputs.august}/skill";
      my.kingdom.mode = "apply";
      my.kingdom.seatFailover = {
        enable = true;
        act = true;
        routes = [ "opus56-ant" "opus56-auto" "opus5-kic" ];
        secondReaders = [ "edge-engineer" "backend-lead" ];
        alarm = {
          enable = true;
          route = "gluck";
          wakeRoutes = [ "opus56-ant" "opus56-auto" "opus5-kic" "default-copilot" ];
        };
        extraSeats = [
          { name = "Herald"; form = "@2c1645942f894dd40d9dfcfb97619c58"; }
          { name = "Keel Answerer"; form = "@d8eb75dc5ddc3adaf3f1a18eece4c788"; }
        ];
      };
      my.spainAlarmWatch = {
        king = "@96447061";
        second = "@86e182fcf2629937d3a5928dd5701a6d";
        mender = "@db5727fe69feb38e67959086ecabcad3";
      };
      my.deployGrantRing = {
        august = inputs.august.packages.${pkgs.stdenv.hostPlatform.system}.august;
        owner = "Backend Strategist";
      };
      my.hush.package = null;
      my.figaroFormsBridge = {
        tunnel = "spain";
        driftCommand = lib.getExe inputs.kingdom.packages.x86_64-linux.figaro-apply;
      };
      my.orderAnswer = {
        tunnel = "spain";
        person = "gluck";
        origins = [
          "https://order.kelliher.dev"
          "https://order.kelliher.info"
          "https://fig.kelliher.dev"
          "https://fig.kelliher.info"
        ];
        august = lib.getExe' inputs.august.packages.${pkgs.stdenv.hostPlatform.system}.august "august";
      };
      my.notifyReader = {
        host = "spain";
        person = "gluck";
        august = lib.getExe' inputs.august.packages.${pkgs.stdenv.hostPlatform.system}.august "august";
      };
      systemd.user.services.august-index = {
        Unit = {
          Description = "The August index of each role follows edits made straight on an issue form";
          After = [ "figaro.service" ];
          StartLimitIntervalSec = 0;
        };
        Service = {
          ExecStart = "${lib.getExe' inputs.august.packages.${pkgs.stdenv.hostPlatform.system}.august "august"} index --follow --deliver";
          Restart = "always";
          RestartSec = 5;
          UMask = "0077";
          NoNewPrivileges = true;
          PrivateTmp = true;
          LockPersonality = true;
          RestrictSUIDSGID = true;
          RestrictAddressFamilies = "AF_UNIX";
          SystemCallArchitectures = "native";
        };
        Install.WantedBy = [ "default.target" ];
      };
      my.figaro = {
        package = inputs.merlin-figaro.packages.${pkgs.stdenv.hostPlatform.system}.figaro;
        daemon.enable = true;
      };
      programs.figaro.daemon = {
        sshAuthSock = "%t/gcr/ssh";
        environment.PATH = fleetPath;
      };
      systemd.user.services.figaro.Service.TimeoutStartSec = lib.mkForce "600s";
      my.fleetLimits = {
        daemon = {
          memoryHigh = "infinity";
          memoryMax = "26G";
          toolsHigh = "22G";
          warnAt = "18G";
        };
        heavy = {
          memoryHigh = "20G";
          memoryMax = "22G";
          cpuWeight = 20;
          ioWeight = 20;
        };
      };
      my.homeBackup = {
        host = "merlin";
        hush = "%h/go/bin/hush";
      };
      my.figaroApprovals = {
        package = inputs.figaro-approvals.packages.${pkgs.stdenv.hostPlatform.system}.figaro-approvals;
        spa = inputs.placet;
      };
      my.ebac.daemon = {
        enable = true;
        environment = {
          PATH = fleetPath;
          SSH_AUTH_SOCK = "%t/gcr/ssh";
          FIGARO_NO_SELF_SPAWN = "1";
        };
        trustedConfigSha256 = "c6351c163681c1f1b3eb705054dc96aae72ea7036aaa4ea7b312fc495c68b83f";
      };
      my.keelDoor = {
        userUnit = false;
        repos = keelDoorRepos;
        environment.PATH = fleetPath;
      };
      systemd.user.services."1password" = {
        Unit = {
          Description = "1Password in the tray";
          PartOf = [ "graphical-session.target" ];
          After = [
            "graphical-session.target"
            "waybar.service"
          ];
          Requisite = [ "graphical-session.target" ];
        };
        Service = {
          ExecStart = "/run/current-system/sw/bin/1password --silent";
          Restart = "on-failure";
          RestartSec = 2;
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
      home.activation.stopEbacGhCacheStopgap = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if ${pkgs.systemd}/bin/systemctl --user --quiet is-active ebac-gh-cache-stopgap.timer 2>/dev/null; then
          run ${pkgs.systemd}/bin/systemctl --user stop ebac-gh-cache-stopgap.timer
        fi
      '';
      home.activation.dropOptOnePasswordAutostart = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        stale="$HOME/.config/autostart/1password.desktop"
        if [ -f "$stale" ] && [ ! -L "$stale" ] && ${pkgs.gnugrep}/bin/grep -q '^Exec=/opt/1Password/' "$stale"; then
          run rm -f "$stale"
        fi
      '';
      my.niri.extra = ''
        output "Dell Inc. DELL U2719D DDZQJS2" {
            mode "2560x1440@59.951"
            position x=0 y=0
        }
        output "Lenovo Group Limited LEN P27h-10 0x58314841" {
            mode "2560x1440@59.951"
            position x=0 y=1440
        }

        window-rule {
            match app-id=r#"^keel-open$"#
            open-on-output "DP-5"
        }
      '';
    };

  workstation = config.flake.modules.nixos.workstation;
  merlinSsh = config.flake.modules.nixos.merlin-ssh;
  merlinBootorder = config.flake.modules.nixos.merlin-bootorder;
  merlinKvm = config.flake.modules.nixos.merlin-kvm;
  keelDoor = config.flake.modules.nixos.keel-door;
  bootMenu = config.flake.modules.nixos.merlin-boot-menu;
  merlinInfra = config.flake.modules.nixos.merlin-infra;
  jeez = config.flake.modules.nixos.jeez;
  workstationHome = config.flake.modules.homeManager.workstation;
  merlinIoAccounting = config.flake.modules.nixos.merlin-io-accounting;
  merlinCores = config.flake.modules.nixos.merlin-cores;
  merlinNixDaemonMemory = config.flake.modules.nixos.merlin-nix-daemon-memory;
  merlinEarlyoom = config.flake.modules.nixos.merlin-earlyoom;
  merlinScratch = config.flake.modules.nixos.merlin-scratch;
in
{
  flake.modules.homeManager.merlin = {
    imports = [
      workstationHome
      merlinHome
    ];
  };
  flake.homeConfigurations = config.flake.lib.mkHost {
    user = "gluck";
    host = "merlin";
    aspects = [ "merlin" ];
  };

  flake.nixosConfigurations.merlin = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      config.flake.nixosModules.merlin
      ../../hardware/merlin/hardware-configuration.nix
      ../../hardware/merlin/boot.nix
    ];
  };

  flake.nixosModules.merlin =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        workstation
        merlinSsh
        merlinBootorder
        merlinKvm
        keelDoor
        bootMenu
        merlinInfra
        jeez
        merlinIoAccounting
        merlinCores
        merlinNixDaemonMemory
        merlinEarlyoom
        merlinScratch
      ];
      assertions = [
        {
          assertion =
            !(builtins.any (lib.hasPrefix "spain-1:") (
              (config.nix.settings.trusted-public-keys or [ ])
              ++ (config.nix.settings.extra-trusted-public-keys or [ ])
            ));
          message = "Merlin trusts no spain-1 signature until Spain builds for it again (s63d).";
        }
      ];
      my.workstation.user = "gluck";
      my.merlinScratch.user = config.my.workstation.user;
      my.keelDoor = {
        user = config.my.workstation.user;
        system = {
          enable = true;
          repos = keelDoorRepos;
        };
      };
      my.merlinInfra.owner = config.my.workstation.user;
      services.jeez = {
        enable = false;
        standby = true;
        database = {
          units = [ ];
          dsn = "host=100.103.40.20 port=5432 dbname=jeez user=jeez_merlin channel_binding=require";
          passfile = "/var/lib/jeez-pg/pgpass";
          rootCert = "/var/lib/jeez-pg/root.crt";
        };
        execDevices = [ "merlin" ];
        svid.trustDomain = "kelliher";
        owners = [ "user:admin" ];
        oidc = {
          issuer = "https://auth.kelliher.info";
          personClients = [ "rou2" ];
          ownerClients = [ "jeez-admin" ];
        };
        listeners = {
          decide = {
            unix = "/run/jeez/decide.sock";
            auth = "peercred";
            serve = [
              "decide"
              "requests"
            ];
          };
          tailnet-admin = {
            tcp = "100.92.208.109:9119";
            auth = "oidc";
            serve = [ "freeze" ];
            tls = {
              certFile = "/var/lib/jeez-cert/fullchain.pem";
              keyFile = "/var/lib/jeez-cert/private.key";
            };
          };
        };
      };
      systemd.services = lib.mkIf config.services.jeez.enable {
        jeez = {
          after = [ "jeez-cert.service" ];
          wants = [ "jeez-cert.service" ];
        };
        jeez-cert = {
          description = "Mint or renew the tailnet certificate jeez serves on merlin.tail34d120.ts.net";
          after = [
            "tailscaled.service"
            "network-online.target"
          ];
          wants = [
            "tailscaled.service"
            "network-online.target"
          ];
          path = [
            config.services.tailscale.package
            pkgs.openssl
          ];
          serviceConfig = {
            Type = "oneshot";
            Restart = "on-failure";
            RestartSec = "30s";
          };
          unitConfig.StartLimitIntervalSec = 0;
          script = ''
            install -d -m 0700 /var/lib/jeez-cert
            before=$(sha256sum /var/lib/jeez-cert/fullchain.pem 2>/dev/null || true)
            tailscale cert --cert-file /var/lib/jeez-cert/fullchain.pem --key-file /var/lib/jeez-cert/private.key merlin.tail34d120.ts.net
            chmod 0400 /var/lib/jeez-cert/private.key
            openssl x509 -noout -checkend 1209600 -in /var/lib/jeez-cert/fullchain.pem
            if [ "$before" != "$(sha256sum /var/lib/jeez-cert/fullchain.pem)" ]; then
              systemctl --no-block try-restart jeez.service
            fi
          '';
        };
      };
      systemd.timers = lib.mkIf config.services.jeez.enable {
        jeez-cert = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "daily";
            RandomizedDelaySec = "1h";
            Persistent = true;
          };
        };
      };
      my.merlinSsh = {
        listenAddress = "100.92.208.109";
        builder = {
          port = 2222;
          clientKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIH5ozXOcnYVTNKRnp6bO7ywYhsuimKYDOg+3yOND2qC spain nix-daemon -> gluck nixremote";
          clientAddress = "100.103.40.20";
        };
      };
      services.openssh = {
        enable = true;
        openFirewall = false;
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PermitRootLogin = "no";
          AllowUsers = [ config.my.merlinSsh.builder.user ];
        };
      };
      networking = {
        hostName = "merlin";
        useDHCP = false;
        useNetworkd = true;
        wireless.iwd = {
          enable = true;
          settings = {
            General = {
              EnableNetworkConfiguration = true;
              "Disable2.4GHz" = true;
            };
            Network.NameResolvingService = "systemd";
          };
        };
      };
      systemd.network = {
        enable = true;
        networks."20-wired" = {
          matchConfig.Driver = "r8169";
          networkConfig.DHCP = "yes";
        };
        wait-online.enable = false;
      };
      services.resolved.enable = true;
      boot.blacklistedKernelModules = [
        "iwlwifi"
        "iwlmvm"
      ];
      boot.extraModprobeConfig = "options mt7921e disable_aspm=1";
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.graphics.enable32Bit = true;
      programs._1password.enable = true;
      hardware.bluetooth = {
        enable = true;
        powerOnBoot = true;
      };
      hardware.nvidia = {
        modesetting.enable = true;
        open = true;
        powerManagement.enable = true;
        package = config.boot.kernelPackages.nvidiaPackages.latest;
      };
      environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
        builtins.toJSON {
          rules = [
            {
              pattern = {
                feature = "procname";
                matches = "niri";
              };
              profile = "Limit Free Buffer Pool On Wayland Compositors";
            }
          ];
          profiles = [
            {
              name = "Limit Free Buffer Pool On Wayland Compositors";
              settings = [
                {
                  key = "GLVidHeapReuseRatio";
                  value = 0;
                }
              ];
            }
          ];
        };
      environment.systemPackages = [
        pkgs.efibootmgr
        (pkgs.writeShellApplication {
          name = "merlin-diag";
          runtimeInputs = with pkgs; [
            coreutils
            gnugrep
            iproute2
            kmod
            util-linux
            systemd
            iwd
          ];
          text = ''
            set +e
            out=/boot/merlin-diag-$(date +%s).txt
            section() {
              printf '\n===== %s\n' "$1"
              shift
              "$@" 2>&1
            }
            {
              section "uname -a" uname -a
              section "nvidia-smi" ${lib.getExe' config.hardware.nvidia.package.bin "nvidia-smi"}
              section "lsmod" sh -c "lsmod | grep -E 'nvidia|nouveau|mt79|iwl|r8169'"
              section "ip -br addr" ip -br addr
              section "ip route" ip route
              section "resolvectl status" resolvectl status
              section "iwctl station list" iwctl station list
              section "networkctl list" networkctl list
              section "rfkill" rfkill
              section "journal warnings" sh -c "journalctl -b -p warning --no-pager | tail -400"
              section "greetd" sh -c "journalctl -b -u greetd --no-pager | tail -100"
              section "uid 1000 graphics" sh -c "journalctl -b _UID=1000 --no-pager | grep -iE 'niri|egl|gbm|drm|nvidia' | tail -200"
              section "/dev/dri" ls -l /dev/dri
              section "/proc/cmdline" cat /proc/cmdline
            } > "$out"
            echo "$out"
          '';
        })
      ];
      virtualisation.docker = {
        enable = true;
        enableOnBoot = false;
      };
      virtualisation.podman.enable = true;
      programs.nix-ld.enable = true;
      services.envfs.enable = true;
      services.gnome.gnome-keyring.enable = true;
      services.gnome.gcr-ssh-agent.enable = true;
      security.pam.services.greetd.enableGnomeKeyring = true;
    };
}
