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
    "figaro-endpoint-tunnel"
  ];
  services = [
    "figaro-approvals"
    "figaro-forms-bridge"
    "figaro"
  ];
  home =
    build:
    (homeManager.lib.homeManagerConfiguration {
      pkgs = stubbed;
      modules =
        map (name: homeModules.${name}) [
          "platform"
          "figaro-approvals"
          "figaro-endpoint"
          "figaro-forms-bridge"
          "merlin-tunnels"
        ]
        ++ [
          {
            home = {
              username = "gluck";
              homeDirectory = "/home/gluck";
              stateVersion = "26.11";
            };
            my.figaroApprovals = {
              package = figaroBuilds.${build};
              spa = pkgs.emptyDirectory;
            };
            my.figaroFormsBridge = {
              package = bridgeBuilds.${build};
              tunnel = "spain";
              driftCommand = "true";
            };
            systemd.user.services.figaro = {
              Unit.Description = "stand-in for the figaro daemon";
              Service.ExecStart = lib.getExe (sleeper "figaro-daemon");
              Install.WantedBy = [ "default.target" ];
            };
          }
        ];
    }).activationPackage;
  homes = lib.genAttrs [
    "first"
    "second"
  ] home;
in
pkgs.testers.runNixOSTest {
  name = "merlin-tunnels";

  nodes.machine = {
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
      "d /home/gluck/.local/state/nix 0755 gluck users -"
      "d /home/gluck/.local/state/nix/profiles 0755 gluck users -"
    ];

    system.extraDependencies = lib.attrValues homes;
  };

  testScript = ''
    import re

    tunnels = ${builtins.toJSON tunnels}
    services = ${builtins.toJSON services}
    homes = ${builtins.toJSON homes}
    profile = "/home/gluck/.local/state/nix/profiles/home-manager"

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

    def switch(generation):
        return user(
            f"sh -c 'nix-env --profile {profile} --set {generation} && {generation}/activate --driver-version 1' 2>&1"
        )

    machine.wait_for_unit("user@1000.service")

    with subtest("the first home-manager switch starts every service and tunnel"):
        switch(homes["first"])
        wait_all_active(services + tunnels)

    with subtest("stopping a service and starting it again brings its tunnel back"):
        user("systemctl --user stop figaro-approvals.service")
        assert not active("figaro-approvals-tunnel")
        user("systemctl --user start figaro-approvals.service")
        wait_all_active(["figaro-approvals", "figaro-approvals-tunnel"])

    with subtest("a restart of the daemon restarts the endpoint tunnel"):
        before = entered("figaro-endpoint-tunnel")
        user("systemctl --user restart figaro.service")
        wait_all_active(["figaro", "figaro-endpoint-tunnel"])
        assert entered("figaro-endpoint-tunnel") != before

    with subtest("a home-manager switch that changes two services leaves every tunnel running"):
        before = {t: entered(t) for t in tunnels}
        output = switch(homes["second"])
        assert re.search(r"Stopping units: .*figaro-approvals\.service", output), output
        assert re.search(r"Starting units: .*figaro-approvals\.service", output), output
        wait_all_active(services + tunnels)
        for tunnel in ["figaro-approvals-tunnel", "figaro-forms-bridge-tunnel"]:
            assert entered(tunnel) != before[tunnel], tunnel

    with subtest("a tunnel that stops does not take its service down"):
        for service, tunnel in zip(services, tunnels):
            user(f"systemctl --user stop {tunnel}.service")
            assert active(service), service
            user(f"systemctl --user start {tunnel}.service")

    with subtest("home-manager switch --rollback returns to the first generation"):
        user(f"nix-env --profile {profile} --rollback")
        assert user(f"readlink -f {profile}").strip() == homes["first"]
        user(f"{profile}/activate --driver-version 1")
        wait_all_active(services + tunnels)
  '';
}
