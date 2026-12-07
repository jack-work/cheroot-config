{
  pkgs,
  nixosModules,
  testIdentity,
  testRecipient,
}:
let
  lib = pkgs.lib;
  clientSecret = "fake-secret-7Qm2";
  bearer = "fake-bearer-k41";
  authority = pkgs.writers.writePython3 "fake-authority" { } ''
    import http.server
    import json
    import urllib.parse


    class Authority(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            size = int(self.headers.get("Content-Length", "0"))
            form = urllib.parse.parse_qs(self.rfile.read(size).decode())
            ok = (form.get("grant_type") == ["client_credentials"]
                  and form.get("client_id") == ["ebac"]
                  and form.get("client_secret") == ["${clientSecret}"])
            with open("/tmp/mints", "a") as f:
                f.write("ok\n" if ok else "refused\n")
            reply = {"access_token": "${bearer}", "expires_in": 3600}
            body = json.dumps(reply if ok else {"error": "invalid_client"})
            self.send_response(200 if ok else 401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body.encode())


    http.server.HTTPServer(("127.0.0.1", 8098), Authority).serve_forever()
  '';
  keel = pkgs.writers.writePython3 "fake-keel" { } ''
    import http.server
    import json


    class Keel(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            ok = self.headers.get("Authorization") == "Bearer ${bearer}"
            body = json.dumps({"path": self.path, "authorized": ok}).encode()
            self.send_response(200 if ok else 401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)


    http.server.HTTPServer(("127.0.0.1", 8099), Keel).serve_forever()
  '';
in
pkgs.testers.runNixOSTest {
  name = "merlin-infra";

  nodes.machine = {
    imports = [
      nixosModules.keel-door
      nixosModules.merlin-infra
    ];

    users.groups.gluck = { };
    users.users.gluck = {
      isNormalUser = true;
      uid = 1000;
      group = "gluck";
    };
    users.users.mallory.isNormalUser = true;
    users.users.probe = {
      isSystemUser = true;
      group = "probe";
    };
    users.groups.probe = { };

    my.keelDoor = {
      user = "gluck";
      system = {
        enable = true;
        repos = [ "jack-example-notes" ];
        base = "http://127.0.0.1:8099";
        tokenUrl = "http://127.0.0.1:8098/api/oidc/token";
      };
    };

    my.merlinInfra = {
      owner = "gluck";
      hushRecipient = testRecipient;
    };
    services.hush = {
      instances.example-seat.kind = "anthropic";
      principals.probe = {
        users = [ "probe" ];
        credentials = [ "example-seat" ];
      };
    };

    systemd.services.fake-authority = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = authority;
    };
    systemd.services.fake-keel = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = keel;
    };

    environment.systemPackages = [
      pkgs.curl
      pkgs.acl
    ];
  };

  testScript = ''
    import json

    sock = "/run/kweb-ebac/threads.sock"
    threads = "/api/r/jack-example-notes/threads"

    def as_user(who, command):
        return machine.succeed(f"runuser -u {who} -- {command}")

    with subtest("first boot: the operator seals the identity and the client secret on this machine"):
        machine.wait_for_unit("multi-user.target")
        machine.succeed(
            "install -d -m 0700 /etc/credstore.encrypted",
            "systemd-creds encrypt --with-key=host --name=identity ${testIdentity} /etc/credstore.encrypted/hush-identity",
            "printf %s ${clientSecret} | systemd-creds encrypt --with-key=host --name=client-secret - /etc/credstore.encrypted/keel-door-client-secret",
        )
        machine.fail("grep -q ${clientSecret} /etc/credstore.encrypted/keel-door-client-secret")
        machine.fail("grep -q AGE-SECRET-KEY /etc/credstore.encrypted/hush-identity")

    machine.shutdown()
    machine.start()

    with subtest("second boot, nobody logged in: no session and no user manager"):
        machine.wait_for_unit("multi-user.target")
        assert machine.succeed("loginctl list-sessions --no-legend | wc -l").strip() == "0"
        machine.fail("systemctl is-active user@1000.service")

    with subtest("the system hush starts from its sealed identity with no keyring"):
        machine.wait_for_unit("hush.service")
        status = json.loads(as_user("hush", "curl -sf --unix-socket /run/hush/admin.sock http://hush/status"))
        assert "example-seat" in json.dumps(status), status
        unit = machine.succeed("systemctl cat hush.service")
        assert "LoadCredentialEncrypted=identity:/etc/credstore.encrypted/hush-identity" in unit, unit
        assert "LoadCredential=identity:" not in unit, unit
        assert machine.succeed("systemctl show hush.service -p BindReadOnlyPaths").count("/etc/hush/resolv.conf:/etc/resolv.conf") == 1

    with subtest("the fence resolver answers on 127.0.0.1 for the hush uid"):
        machine.wait_for_unit("dnsmasq.service")
        machine.wait_for_unit("hush-fence.service")
        machine.succeed("ss -lun | grep -q '127.0.0.1:53 '")

    with subtest("hush's principal socket answers its user and refuses the owner"):
        machine.succeed("test -S /run/hush/probe.sock")
        code = as_user("probe", "curl -s -o /dev/null -w '%{http_code}' --unix-socket /run/hush/probe.sock http://hush/cred/example-seat").strip()
        assert code == "503", code
        machine.fail("runuser -u gluck -- curl -s --unix-socket /run/hush/probe.sock http://hush/cred/example-seat")

    with subtest("keel-door is the system's: its own account, socket-activated, the owner reaches it"):
        machine.wait_for_unit("keel-door.socket")
        owner = machine.succeed(f"stat -c '%U %G' {sock}").strip()
        assert owner == "keel-door keel-door", owner
        acl = machine.succeed(f"getfacl -cp {sock}").split()
        assert sorted(acl) == sorted(["user::rw-", "user:gluck:rw-", "group::---", "mask::rw-", "other::---"]), acl
        directory = machine.succeed("stat -c '%U %a' /run/kweb-ebac").strip()
        assert directory == "root 755", directory
        machine.wait_for_open_port(8098)
        machine.wait_for_open_port(8099)
        body = json.loads(as_user("gluck", f"curl -sf --unix-socket {sock} 'http://keel{threads}'"))
        assert body == {"path": threads, "authorized": True}, body
        assert machine.succeed("systemctl show keel-door.service -p User --value").strip() == "keel-door"

    with subtest("one mint serves many requests"):
        for _ in range(4):
            as_user("gluck", f"curl -sf --unix-socket {sock} 'http://keel{threads}'")
        assert machine.succeed("cat /tmp/mints").split() == ["ok"], machine.succeed("cat /tmp/mints")

    with subtest("another account cannot reach the door, and the secret is only in keel-door's credentials"):
        machine.fail(f"runuser -u mallory -- curl -s --unix-socket {sock} 'http://keel{threads}'")
        machine.fail("runuser -u gluck -- cat /run/credentials/keel-door.service/client-secret")
        machine.fail("runuser -u hush -- cat /run/credentials/keel-door.service/client-secret")
  '';
}
