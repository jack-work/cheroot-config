{
  pkgs,
  homeManager,
  homeModules,
  nixosModules,
}:
let
  lib = pkgs.lib;
  token = "fake-ebac-bearer";
  hush = pkgs.writeShellApplication {
    name = "hush";
    text = ''
      [ "$*" = "oauth get ebac" ] || exit 2
      echo ${token}
    '';
  };
  keel = pkgs.writers.writePython3 "fake-keel" { } ''
    import http.server
    import json


    class Keel(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/sink"):
                with open("/tmp/sink-hits", "a") as f:
                    f.write(self.headers.get("Authorization", "none") + "\n")
            if "redirect=1" in self.path:
                self.send_response(302)
                self.send_header("Location", "http://127.0.0.1:8099/sink")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            ok = self.headers.get("Authorization") == "Bearer ${token}"
            body = json.dumps({"path": self.path, "authorized": ok}).encode()
            self.send_response(200 if ok else 401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)


    http.server.HTTPServer(("127.0.0.1", 8099), Keel).serve_forever()
  '';
  home =
    (homeManager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        homeModules.keel-door
        {
          home = {
            username = "gluck";
            homeDirectory = "/home/gluck";
            stateVersion = "26.11";
          };
          my.keelDoor = {
            repos = [ "jack-captains-log-entries" ];
            base = "http://127.0.0.1:8099";
            tokenCommand = "${lib.getExe hush} oauth get ebac";
          };
        }
      ];
    }).activationPackage;
in
pkgs.testers.runNixOSTest {
  name = "merlin-keel-door";

  nodes.machine = {
    imports = [ nixosModules.keel-door ];
    my.keelDoor.user = "gluck";

    users.groups.gluck = { };
    users.users.gluck = {
      isNormalUser = true;
      uid = 1000;
      group = "gluck";
      linger = true;
    };
    users.users.mallory.isNormalUser = true;

    systemd.services.fake-keel = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = keel;
    };

    systemd.tmpfiles.rules = [
      "d /home/gluck/.local 0755 gluck gluck -"
      "d /home/gluck/.local/state 0755 gluck gluck -"
      "d /home/gluck/.local/state/nix 0755 gluck gluck -"
      "d /home/gluck/.local/state/nix/profiles 0755 gluck gluck -"
    ];

    environment.systemPackages = [
      pkgs.curl
      pkgs.bubblewrap
    ];
    system.extraDependencies = [ home ];
  };

  testScript = ''
    import json

    sock = "/run/kweb-ebac/threads.sock"
    profile = "/home/gluck/.local/state/nix/profiles/home-manager"
    threads = "/api/r/jack-captains-log-entries/threads"
    events = "/api/v1/r/jack-captains-log-entries/events?after=0&limit=500"

    def user(command, who="gluck"):
        return machine.succeed(f"runuser -u {who} -- env XDG_RUNTIME_DIR=/run/user/1000 {command}")

    def code(path, method="GET", who="gluck", wrap=""):
        return user(
            f"{wrap} curl -s -o /dev/null -w '%{{http_code}}' -X {method} --unix-socket {sock} 'http://keel{path}'",
            who,
        ).strip()

    machine.wait_for_unit("user@1000.service")
    machine.wait_for_unit("fake-keel.service")
    machine.wait_for_open_port(8099)

    with subtest("the system makes the door's directory, owned by the account, closed to everyone else"):
        assert machine.succeed("stat -c '%U %G %a' /run/kweb-ebac").strip() == "gluck gluck 700"

    with subtest("a home-manager switch starts the door on ebac's built-in path"):
        user(f"sh -c 'nix-env --profile {profile} --set ${home} && ${home}/activate --driver-version 1'")
        machine.wait_until_succeeds(
            "runuser -u gluck -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user is-active keel-door.service",
            timeout=30,
        )
        machine.wait_until_succeeds(f"test -S {sock}", timeout=30)
        assert machine.succeed(f"stat -c '%U %a' {sock}").strip() == "gluck 600"

    with subtest("threads and events of a listed repo reach keel with the bearer from the token command"):
        body = json.loads(user(f"curl -sf --unix-socket {sock} 'http://keel{threads}'"))
        assert body == {"path": threads, "authorized": True}, body
        body = json.loads(user(f"curl -sf --unix-socket {sock} 'http://keel{events}'"))
        assert body == {"path": events, "authorized": True}, body

    with subtest("an unlisted repo, another path and any write are refused"):
        assert code("/api/r/jack-scratch/threads") == "403"
        assert code("/api/r/jack-captains-log-entries/refs") == "403"
        assert code(threads, method="POST") == "405"

    with subtest("a redirect from keel comes back as the answer and the bearer never follows it"):
        assert code(threads + "?redirect=1") == "302"
        machine.fail("test -e /tmp/sink-hits")

    with subtest("another account cannot reach the socket"):
        machine.fail(f"runuser -u mallory -- curl -s --unix-socket {sock} 'http://keel{threads}'")

    with subtest("inside a sandbox that masks the runtime dir, as ebac's plugins run, the door still answers"):
        bwrap = "bwrap --dev-bind / / --unshare-user --disable-userns --unshare-pid --proc /proc --die-with-parent --tmpfs /run/user/1000 --"
        assert code(threads, wrap=bwrap) == "200"
        machine.fail(f"runuser -u gluck -- {bwrap} test -e /run/user/1000/systemd")
  '';
}
