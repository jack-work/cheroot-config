{ inputs, config, ... }:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inherit (pkgs) lib;
      lockGate = config.flake.lib.lockGate;
      realLock = builtins.fromJSON (builtins.readFile ../flake.lock);

      fakeSshLock = {
        root = "root";
        nodes = {
          root = { };
          nixpkgs.locked = {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
          };
          keel = {
            locked = {
              type = "git";
              url = "ssh://git@example.invalid/keel.git";
            };
            original = {
              type = "git";
              url = "git+ssh://git@example.invalid/keel.git";
            };
          };
        };
      };

      fakePathLock = {
        root = "root";
        nodes = {
          root = { };
          nixpkgs.locked = {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
          };
          local = {
            locked = {
              type = "path";
              path = "/tmp/local-input";
            };
          };
        };
      };

      fakeDualNixpkgsLock = {
        root = "root";
        nodes = {
          root = { };
          nixpkgs.locked = {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
          };
          nixpkgs_2.locked = {
            type = "github";
            owner = "NixOS";
            repo = "nixpkgs";
          };
        };
      };

      fakeKcPkg = pkgs.writeShellScriptBin "kc" ''
        echo "kc stub"
      '';

      fakeDriftCheck = pkgs.writeShellScriptBin "drift-check" "exit 0";

      fakeCaptainsLogSrc = pkgs.runCommand "fake-captains-log-src" { } ''
        mkdir -p $out/skills/captains-log $out/cmd/cl
        echo "# skill" > $out/skills/captains-log/SKILL.md
      '';

      fakeClPkg = (pkgs.writeShellScriptBin "cl" "exit 0") // {
        skill = pkgs.writeTextDir "SKILL.md" "# skill";
      };

      sampleNixos =
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.modules.nixos.remote-builder-host
            {
              my.remoteBuilderHost = {
                enable = true;
                clientKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIH5ozXOcnYVTNKRnp6bO7ywYhsuimKYDOg+3yOND2qC sample";
                clientAddress = "192.0.2.20";
                clientSigningKey = "sample-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
              };
            }
            config.flake.modules.nixos.base
            config.flake.modules.nixos.shell
            config.flake.modules.nixos.tmux
            config.flake.modules.nixos.editor
            config.flake.modules.nixos.git
            config.flake.modules.nixos.go
            config.flake.modules.nixos.heavy
            config.flake.modules.nixos.figaro
            config.flake.modules.nixos.hush
            config.flake.modules.nixos.keel
            config.flake.modules.nixos.captains-log
            {
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
              system.stateVersion = "26.11";
              my.heavy.enable = true;
              users.users.operator = {
                isNormalUser = true;
                uid = 1000;
              };
              my.figaro = {
                mode = "house";
                owner = "operator";
                credo = "Sample shared credo.";
                outfits.builder.system = {
                  provider = "gateway";
                  model = "sample-model";
                };
              };
              my.hush = {
                agent.enable = true;
                cred = {
                  enable = true;
                  recipient = "age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p";
                  identityFile = "/var/lib/hush-cred/identity.agekey";
                  instances.sample = {
                    kind = "chatgpt";
                  };
                };
              };
              my.keel = {
                enable = true;
                package = fakeKcPkg;
                baseUrl = "https://keel.example.invalid";
                oidcIssuer = "https://auth.example.invalid";
              };
              my.captainsLog.service = {
                enable = true;
                package = fakeClPkg;
                instance = "/var/lib/sample-log";
                ownerUser = "operator";
                appenders.sbx = {
                  ops = [ "append" ];
                };
              };
            }
          ];
        }).config;

      missingSrcNixos =
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.modules.nixos.keel
            config.flake.modules.nixos.captains-log
            {
              my.keel.enable = true;
              my.captainsLog.service.enable = true;
            }
          ];
        }).config;

      missingSrcFailed = map (a: a.message) (
        builtins.filter (a: !a.assertion) missingSrcNixos.assertions
      );

      figaroModeNixos =
        mode:
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.modules.nixos.figaro
            {
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
              system.stateVersion = "26.11";
              users.users.operator = {
                isNormalUser = true;
                uid = 1000;
              };
              my.figaro = {
                inherit mode;
              }
              // lib.optionalAttrs (mode != "estate") { owner = "operator"; };
            }
          ];
        }).config;
      aliasNixos = figaroModeNixos "system";
      estateNixos = figaroModeNixos "estate";

      containerNixos =
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            config.flake.modules.nixos.figaro
            {
              my.figaro = {
                mode = "container";
                outfits.shell.system.tools = [ "bash" ];
              };
            }
          ];
        }).config;

      sampleHm =
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = map (n: config.flake.modules.homeManager.${n}) config.flake.lib.coreAspects ++ [
            config.flake.modules.homeManager.heavy
            config.flake.modules.homeManager.keel
            config.flake.modules.homeManager.captains-log
            config.flake.modules.homeManager.figaro-forms-bridge
            config.flake.modules.homeManager.remote-builder-host
            {
              my.remoteBuilderHost = {
                enable = true;
                clientKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIH5ozXOcnYVTNKRnp6bO7ywYhsuimKYDOg+3yOND2qC sample";
                clientAddress = "192.0.2.20";
                clientSigningKey = "sample-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
              };
              my.figaroFormsBridge = {
                tunnel = "edge-host";
                driftCommand = lib.getExe fakeDriftCheck;
              };
              home.username = "operator";
              home.homeDirectory = "/home/operator";
              my.keel = {
                package = fakeKcPkg;
                baseUrl = "https://keel.example.invalid";
                oidcIssuer = "https://auth.example.invalid";
              };
              my.captainsLog = {
                src = fakeCaptainsLogSrc;
                package = fakeClPkg;
                timers.enable = true;
              };
              my.figaro = {
                credo = "User credo.";
                outfits.fast.system.ttl = "1h";
              };
            }
          ];
        }).config;
      figaroHome =
        daemon:
        (inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            config.flake.modules.homeManager.base
            config.flake.modules.homeManager.figaro
            {
              home.username = "operator";
              home.homeDirectory = "/home/operator";
              my.figaro.daemon.enable = daemon;
            }
          ];
        }).config;
      bridge = sampleHm.systemd.user.services.figaro-forms-bridge.Service;
      bridgeTunnel = sampleHm.systemd.user.services.figaro-forms-bridge-tunnel;
    in
    {
      checks = {
        niri-wallpaper =
          let
            standIn = pkgs.writeShellScriptBin "swaybg" ''printf '%s\n' "$@" > "$SWAYBG_LOG"'';
            wallpapers = {
              landscape = "/wall/landscape.jpg";
              portrait = "/wall/portrait.jpg";
            };
            nixosLauncher = pkgs.callPackage ../pkgs/niri-wallpaper.nix {
              inherit wallpapers;
              swaybgCommand = lib.getExe standIn;
              jqCommand = lib.getExe pkgs.jq;
            };
            archLauncher = pkgs.callPackage ../pkgs/niri-wallpaper.nix { inherit wallpapers; };
          in
          pkgs.runCommand "niri-wallpaper"
            {
              nativeBuildInputs = [ pkgs.shellcheck ];
              fixtures = ../tests/niri-outputs;
            }
            ''
              mkdir bin
              printf '#!%s\ncat "$FIXTURE"\n' "${pkgs.runtimeShell}" > bin/niri
              chmod +x bin/niri

              expect() {
                local launcher=$1 fixture=$2
                shift 2
                printf '%s\n' "$@" > want
                FIXTURE=$fixtures/$fixture.json SWAYBG_LOG=got PATH=$PWD/bin:$PATH bash "$launcher" || return 1
                diff -u want got
              }

              suite() {
                local l=$1
                expect "$l" portrait-and-landscape \
                  -o '*' -m fill -i /wall/landscape.jpg \
                  -o DP-1 -m fill -i /wall/landscape.jpg \
                  -o DP-2 -m fill -i /wall/portrait.jpg &&
                expect "$l" landscape-only \
                  -o '*' -m fill -i /wall/landscape.jpg \
                  -o DP-1 -m fill -i /wall/landscape.jpg \
                  -o HDMI-A-1 -m fill -i /wall/landscape.jpg &&
                expect "$l" rotated \
                  -o '*' -m fill -i /wall/landscape.jpg \
                  -o DP-1 -m fill -i /wall/portrait.jpg \
                  -o DP-3 -m fill -i /wall/landscape.jpg &&
                expect "$l" none \
                  -o '*' -m fill -i /wall/landscape.jpg
              }

              for l in ${lib.getExe nixosLauncher} ${lib.getExe archLauncher}; do
                [ "$(head -n1 "$l")" = "#!/usr/bin/env bash" ]
                shellcheck "$l"
              done

              suite ${lib.getExe nixosLauncher}

              mkdir arch
              ln -s ${lib.getExe standIn} arch/swaybg
              ln -s ${lib.getExe pkgs.jq} arch/jq
              PATH=$PWD/arch:$PATH suite ${lib.getExe archLauncher}

              sed 's/\.logical\.height > \.logical\.width/.logical.height < .logical.width/' ${lib.getExe nixosLauncher} > sabotaged
              if cmp -s sabotaged ${lib.getExe nixosLauncher}; then
                echo "canary: the sabotage changed nothing" >&2
                exit 1
              fi
              if suite sabotaged >/dev/null 2>&1; then
                echo "canary: a launcher that swaps portrait and landscape passed the suite" >&2
                exit 1
              fi

              touch $out
            '';

        lock-github-only =
          assert lockGate.assertGithubOnlyLock realLock;
          assert !(builtins.tryEval (lockGate.assertGithubOnlyLock fakeSshLock)).success;
          assert !(builtins.tryEval (lockGate.assertGithubOnlyLock fakePathLock)).success;
          assert !(builtins.tryEval (lockGate.assertGithubOnlyLock fakeDualNixpkgsLock)).success;
          pkgs.runCommand "charter-lock-github-only" { } ''
            echo "verified github-only charter lock (${toString (builtins.length (builtins.attrNames realLock.nodes))} nodes, 1 nixpkgs)" > $out
          '';

        charter-zero-host-leaks =
          let
            forbiddenRegex = builtins.concatStringsSep "|" [
              "\\bgluk\\b"
              "\\bspain\\b"
              "\\bcheroot\\b"
              "\\bmerlin\\b"
              "\\bmarlowe\\b"
              "\\bgioco\\b"
              "\\bbach\\b"
              "\\bleob\\b"
              "\\bsego\\b"
              "\\bpucc\\b"
              "\\bross\\b"
              "\\bverd\\b"
              "\\bbarr\\b"
              "kelliher\\.info"
              "tail34d120"
              "100\\.103\\."
              "100\\.74\\."
              "100\\.92\\."
              "sopsFile"
              "git\\+ssh://"
            ];
          in
          pkgs.runCommand "charter-zero-host-leaks"
            {
              nativeBuildInputs = [
                pkgs.ripgrep
                pkgs.findutils
              ];
              inherit forbiddenRegex;
            }
            ''
              if rg -n "$forbiddenRegex" ${../.} --glob '*.nix' --glob '!**/checks.nix'; then
                echo "charter contains host, IP, domain, sops, or git+ssh references" >&2
                exit 1
              fi
              echo "zero host/IP/port/sops leaks in charter nix modules" > $out
            '';

        charter-eval-aspects =
          assert sampleNixos.services.figaro.enable;
          assert sampleNixos.services.figaro.mode == "house";
          assert sampleNixos.services.figaro.settings.authz.owner == "user:1000";
          assert !sampleNixos.services.figaro.settings.sandbox.local_tools;
          assert aliasNixos.services.figaro.mode == "house";
          assert builtins.any (lib.hasInfix "is house mode") aliasNixos.warnings;
          assert estateNixos.services.figaro.mode == "estate";
          assert !((estateNixos.services.figaro.settings.authz or { }) ? owner);
          assert sampleNixos.services.figaro.outfits.builder.system.credo == "Sample shared credo.";
          assert sampleNixos.services.hush-cred.enable;
          assert sampleNixos.services.hush-agent.enable;
          assert sampleNixos.systemd.services ? captains-log-append;
          assert sampleNixos.systemd.slices ? heavy;
          assert !(lib.hasInfix "--dport 7481" sampleNixos.networking.firewall.extraCommands);
          assert lib.hasInfix "-s 192.0.2.20 -p tcp --dport 22 -j nixos-fw-accept"
            sampleNixos.networking.firewall.extraCommands;
          assert builtins.elem "sample-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
            sampleNixos.nix.settings.extra-trusted-public-keys;
          assert !(builtins.elem "nixremote" (sampleNixos.nix.settings.trusted-users or [ ]));
          assert builtins.any (lib.hasInfix "my.keel.package") missingSrcFailed;
          assert builtins.any (lib.hasInfix "my.captainsLog.service") missingSrcFailed;
          assert sampleHm.systemd.user.slices ? heavy;
          assert sampleHm.systemd.user.timers ? captains-log-snapshot;
          assert sampleHm.xdg.configFile ? "figaro/outfits/fast.toml";
          assert sampleHm.systemd.user.services ? figaro-forms-bridge;
          assert builtins.any (p: lib.getName p == "remote-builder-host-setup") sampleHm.home.packages;
          assert
            builtins.match ".*/bin/figaro-forms-bridge --edge --port 7481 --admin admin --drift-command /nix/store/[^ ]+/bin/drift-check --peer 127.0.0.1" (
              lib.concatStringsSep " " (lib.toList bridge.ExecStart)
            ) != null;
          assert lib.toList bridge.LoadCredential == [ "edge:%h/.config/figaro-forms-bridge/edge-token" ];
          assert bridge.ProtectSystem == "strict" && bridge.ProtectHome == "read-only";
          assert !(sampleHm.xdg.configFile ? "hush/commands/figaro-forms-bridge/command.toml");
          assert lib.hasSuffix "-R 127.0.0.1:7481:127.0.0.1:7481 edge-host" (
            lib.concatStringsSep " " (lib.toList bridgeTunnel.Service.ExecStart)
          );
          assert bridgeTunnel.Unit.Requires == [ "figaro-forms-bridge.service" ];
          assert !((figaroHome false).systemd.user.services ? figaro);
          assert (figaroHome true).systemd.user.services ? figaro;
          assert !(sampleHm.systemd.user.services ? figaro);
          assert containerNixos.services.figaro-container.enable;
          assert lib.getName containerNixos.services.figaro-container.package == "figaro";
          assert containerNixos.containers.figaro.config.services.figaro.outfits ? shell;
          pkgs.runCommand "charter-eval-aspects"
            {
              nixosDrv = builtins.unsafeDiscardStringContext sampleNixos.system.build.toplevel.drvPath;
              hmDrv = builtins.unsafeDiscardStringContext sampleHm.home.activationPackage.drvPath;
            }
            ''
              printf 'nixos=%s\nhm=%s\n' "$nixosDrv" "$hmDrv" > $out
            '';
      };
    };
}
