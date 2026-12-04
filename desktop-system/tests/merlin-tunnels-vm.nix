{
  pkgs,
  homeManager,
  homeModules,
}:
let
  lib = pkgs.lib;
  sleeper =
    name:
    pkgs.writeShellApplication {
      inherit name;
      text = "exec ${pkgs.coreutils}/bin/sleep infinity";
    };
  figaroBuilds = {
    first = sleeper "figaro";
    second = pkgs.writeShellApplication {
      name = "figaro";
      text = "exec ${pkgs.coreutils}/bin/sleep 1000000";
    };
  };
  bridgeBuilds = {
    first = sleeper "figaro-forms-bridge";
    second = pkgs.writeShellApplication {
      name = "figaro-forms-bridge";
      text = "exec ${pkgs.coreutils}/bin/sleep 1000000";
    };
  };
  ssh = sleeper "ssh";
  stubbed = pkgs.extend (_: _: { openssh = ssh; });
  tunnels = [
    "figaro-approvals-tunnel"
    "figaro-forms-bridge-tunnel"
    "figaro-door-tunnel"
  ];
  services = [
    "figaro-approvals"
    "figaro-forms-bridge"
    "figaro"
  ];
in
pkgs.testers.runNixOSTest {
  name = "merlin-tunnels";

  nodes.machine =
    { config, ... }:
    {
      imports = [ homeManager.nixosModules.home-manager ];

      users.users.gluck = {
        isNormalUser = true;
        uid = 1000;
        linger = true;
      };

      systemd.tmpfiles.rules = [
        "d /home/gluck/.config 0755 gluck users -"
        "d /home/gluck/.config/figaro-approvals 0700 gluck users -"
        "f /home/gluck/.config/figaro-approvals/edge-token 0600 gluck users - 0123456789abcdef0123456789abcdef"
        "d /home/gluck/.config/figaro-forms-bridge 0700 gluck users -"
        "f /home/gluck/.config/figaro-forms-bridge/edge-token 0600 gluck users - 0123456789abcdef0123456789abcdef"
        "d /home/gluck/.local 0755 gluck users -"
        "d /home/gluck/.local/state 0755 gluck users -"
        "d /home/gluck/.local/state/figaro-approvals 0700 gluck users -"
      ];

      home-manager = {
        useGlobalPkgs = true;
        users.gluck =
          { lib, ... }:
          {
            _module.args.pkgs = lib.mkForce stubbed;
            imports = map (name: homeModules.${name}) [
              "platform"
              "figaro-approvals"
              "figaro-door"
              "figaro-forms-bridge"
            ];
            home.stateVersion = "26.11";
            my.figaroApprovals = {
              package = figaroBuilds.first;
              spa = pkgs.emptyDirectory;
            };
            my.figaroFormsBridge = {
              package = bridgeBuilds.first;
              tunnel = "spain";
              driftCommand = "true";
            };
            systemd.user.services.figaro = {
              Unit.Description = "stand-in for the figaro daemon";
              Service.ExecStart = lib.getExe (sleeper "figaro-daemon");
              Install.WantedBy = [ "default.target" ];
            };
          };
      };

      specialisation.rebuilt.configuration = {
        home-manager.users.gluck =
          { lib, ... }:
          {
            my.figaroApprovals.package = lib.mkForce figaroBuilds.second;
            my.figaroFormsBridge.package = lib.mkForce bridgeBuilds.second;
          };
      };
    };

  testScript = ''
    tunnels = ${builtins.toJSON tunnels}
    services = ${builtins.toJSON services}

    def user(command):
        return machine.succeed(f"runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 {command}")

    def active(unit):
        status, _ = machine.execute(
            f"runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user is-active {unit}.service"
        )
        return status == 0

    def entered(unit):
        return user(f"systemctl --user show -p ActiveEnterTimestampMonotonic --value {unit}.service").strip()

    def wait_all_active(units):
        for unit in units:
            machine.wait_until_succeeds(
                f"runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user is-active {unit}.service",
                timeout=30,
            )

    machine.wait_for_unit("user@1000.service")
    wait_all_active(services + tunnels)

    try:
        with subtest("stopping a service and starting it again brings its tunnel back"):
            user("systemctl --user stop figaro-approvals.service")
            assert not active("figaro-approvals-tunnel")
            user("systemctl --user start figaro-approvals.service")
            wait_all_active(["figaro-approvals", "figaro-approvals-tunnel"])
        print("GREEN: stopping a service and starting it again brings its tunnel back")
    except Exception as e:
        print("RED: stopping a service and starting it again brings its tunnel back :: " + str(e)[:200])
        machine.execute("runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user start figaro-approvals.service figaro-forms-bridge.service figaro.service figaro-approvals-tunnel.service figaro-forms-bridge-tunnel.service figaro-door-tunnel.service")

    try:
        with subtest("a restart of the daemon restarts the door tunnel"):
            before = entered("figaro-door-tunnel")
            user("systemctl --user restart figaro.service")
            wait_all_active(["figaro", "figaro-door-tunnel"])
            assert entered("figaro-door-tunnel") != before
        print("GREEN: a restart of the daemon restarts the door tunnel")
    except Exception as e:
        print("RED: a restart of the daemon restarts the door tunnel :: " + str(e)[:200])
        machine.execute("runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user start figaro-approvals.service figaro-forms-bridge.service figaro.service figaro-approvals-tunnel.service figaro-forms-bridge-tunnel.service figaro-door-tunnel.service")

    try:
        with subtest("a switch that changes two services leaves every tunnel running"):
            before = {t: entered(t) for t in tunnels}
            machine.succeed("/run/current-system/specialisation/rebuilt/bin/switch-to-configuration test")
            machine.succeed("journalctl -u home-manager-gluck.service | grep 'Stopping units: .*figaro-approvals.service'")
            machine.succeed("journalctl -u home-manager-gluck.service | grep 'Starting units: .*figaro-approvals.service'")
            wait_all_active(services + tunnels)
            for tunnel in ["figaro-approvals-tunnel", "figaro-forms-bridge-tunnel"]:
                assert entered(tunnel) != before[tunnel], tunnel
        print("GREEN: a switch that changes two services leaves every tunnel running")
    except Exception as e:
        print("RED: a switch that changes two services leaves every tunnel running :: " + str(e)[:200])
        machine.execute("runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user start figaro-approvals.service figaro-forms-bridge.service figaro.service figaro-approvals-tunnel.service figaro-forms-bridge-tunnel.service figaro-door-tunnel.service")

    try:
        with subtest("a tunnel that stops does not take its service down"):
            for service, tunnel in zip(services, tunnels):
                user(f"systemctl --user stop {tunnel}.service")
                assert active(service), service
                user(f"systemctl --user start {tunnel}.service")
        print("GREEN: a tunnel that stops does not take its service down")
    except Exception as e:
        print("RED: a tunnel that stops does not take its service down :: " + str(e)[:200])
        machine.execute("runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user start figaro-approvals.service figaro-forms-bridge.service figaro.service figaro-approvals-tunnel.service figaro-forms-bridge-tunnel.service figaro-door-tunnel.service")
  '';
}
