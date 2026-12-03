{ pkgs, merlinSsh }:
let
  address = "100.92.208.109";
in
pkgs.testers.runNixOSTest {
  name = "merlin-ssh-bind";

  nodes.merlin = {
    imports = [ merlinSsh ];
    services.openssh.enable = true;
    my.merlinSsh = {
      listenAddress = address;
      builder = {
        port = 2222;
        clientAddress = "100.103.40.20";
        clientKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIH5ozXOcnYVTNKRnp6bO7ywYhsuimKYDOg+3yOND2qC test";
        clientSigningKey = "test-1:9aBltrVUZU3rVBT7nWaUFAXoJjVcwfsVw0PdriywiSc=";
      };
    };
  };

  nodes.plain = {
    services.openssh = {
      enable = true;
      ports = [ ];
      listenAddresses = [
        {
          addr = address;
          port = 2222;
        }
      ];
    };
  };

  testScript = ''
    def bring_up_tailnet_address(machine):
        machine.succeed("ip link add tailscale0 type dummy")
        machine.succeed("ip link set tailscale0 up")
        machine.succeed("ip addr add ${address}/32 dev tailscale0")

    start_all()

    with subtest("a plain ListenAddress loses the race and stays down"):
        plain.wait_until_succeeds("systemctl is-failed sshd.service")
        plain.succeed("journalctl -u sshd.service | grep -E 'Cannot assign requested address|Cannot bind any address'")
        bring_up_tailnet_address(plain)
        plain.sleep(3)
        plain.fail("ssh-keyscan -T 3 -p 2222 ${address} | grep ssh-ed25519")

    with subtest("the socket exists before the address and answers once it arrives"):
        merlin.wait_for_unit("sshd.socket")
        merlin.fail("ip -4 addr show | grep ${address}")
        merlin.succeed("ss -ltn | grep '${address}:2222'")
        bring_up_tailnet_address(merlin)
        merlin.wait_until_succeeds("ssh-keyscan -T 3 -p 2222 ${address} | grep ssh-ed25519")

    with subtest("nothing else of sshd listens"):
        merlin.fail("ss -ltn | grep -E ':22[[:space:]]'")
        merlin.succeed("test \"$(ss -Hltn | awk '{print $4}' | grep -c ':2222$')\" = 1")
  '';
}
