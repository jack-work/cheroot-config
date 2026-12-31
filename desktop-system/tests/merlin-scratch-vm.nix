{ pkgs, nixosModules }:
pkgs.testers.runNixOSTest {
  name = "merlin-scratch";

  nodes.machine =
    { pkgs, ... }:
    {
      imports = [ nixosModules.merlin-scratch ];
      my.merlinScratch.user = "gluck";
      users.users.gluck.isNormalUser = true;
      security.sudo.wheelNeedsPassword = false;
      users.users.gluck.extraGroups = [ "wheel" ];
      environment.systemPackages = [
        pkgs.btrfs-progs
        pkgs.cryptsetup
        pkgs.e2fsprogs
      ];
      nix.settings.sandbox = false;
      nix.settings.substituters = pkgs.lib.mkForce [ ];
      virtualisation = {
        memorySize = 2048;
        cores = 4;
        writableStore = true;
        qemu.options = [
          "-drive file=big.img,if=none,id=big,format=raw,discard=unmap"
          "-device nvme,serial=2330E86498DC,drive=big"
          "-drive file=other.img,if=none,id=other,format=raw,discard=unmap"
          "-device nvme,serial=OTHER,drive=other"
        ];
      };
    };

  testScript = ''
    import os
    import subprocess

    P2 = "8d7776ed-5a6a-4b6a-9610-8f534c35ac3d"
    BYID = f"/dev/disk/by-partuuid/{P2}"
    MIB32 = 32 * 1024 * 1024
    os.makedirs(machine.state_dir, exist_ok=True)
    for name in ["big.img", "other.img"]:
        subprocess.run(["truncate", "-s", "1000204886016", str(machine.state_dir / name)], check=True)

    machine.start()
    machine.wait_for_unit("multi-user.target")

    def disk(serial):
        return machine.succeed(f"lsblk -dnro NAME,SERIAL | awk '$2 == \"{serial}\" {{print \"/dev/\" $1}}'").strip()

    BIG = disk("2330E86498DC")
    OTHER = disk("OTHER")

    def table(disk, size=1111490560, uuid=P2):
        machine.succeed(
            f"wipefs -qa {disk}; printf 'label: gpt\\n"
            "start=2048, size=614400, uuid=4a670aaf-7edf-42b8-977d-da3e039d94a2\\n"
            f"start=618496, size={size}, uuid={uuid}\\n' | sfdisk -q --wipe always {disk}; udevadm settle"
        )

    def head():
        return machine.succeed(f"head -c {MIB32} {BYID} | sha256sum")

    def refused(words, typed="format"):
        before = head()
        rc, out = machine.execute(f"echo {typed} | merlin-530 2>&1")
        print(out)
        assert rc != 0 and words in out, out
        assert before == head()
        machine.fail("test -e /var/lib/merlin-530/key")

    def tool(args="", typed="", ok=True):
        rc, out = machine.execute(f"echo {typed} | merlin-530 {args} 2>&1")
        print(out)
        assert (rc == 0) == ok, out
        return out

    with subtest("a boot without the key file is clean and skips the unit"):
        assert machine.succeed("systemctl show merlin-530 -p ConditionResult --value").strip() == "no"
        assert machine.succeed("systemctl --failed --no-legend | wc -l").strip() == "0"

    with subtest("wrong disk"):
        table(OTHER)
        refused("not on the disk with the serial number")
        machine.succeed(f"wipefs -qa {OTHER}; partprobe {OTHER} || blockdev --rereadpt {OTHER}; udevadm settle")

    with subtest("no such partition"):
        table(BIG, uuid="11111111-2222-3333-4444-555555555555")
        assert "there is no partition" in tool(typed="format", ok=False)

    with subtest("wrong size"):
        table(BIG, size=1111488512)
        refused("sectors, expected")

    table(BIG)
    with subtest("another word than format"):
        refused("you did not type format", typed="yes")

    with subtest("a file system on it, not mounted and mounted"):
        machine.succeed(f"mkfs.ext4 -q -E lazy_itable_init=1,nodiscard {BYID}")
        refused("is not empty: it holds ext4")
        machine.succeed(f"mkdir -p /m; mount -o ro {BYID} /m")
        refused("is mounted at /m")
        machine.succeed(f"umount /m; wipefs -qa {BYID}")

    with subtest("part of a mounted btrfs"):
        machine.succeed(
            f"truncate -s 1G /tmp/l; L=$(losetup -f --show /tmp/l); mkfs.btrfs -qfK -d single -m single $L {BYID}; "
            "udevadm settle; btrfs device scan; mount $L /m"
        )
        refused("belongs to a mounted btrfs")
        machine.succeed(f"umount /m; losetup -D; wipefs -qa {BYID}")

    with subtest("held by another mapping"):
        machine.succeed(f"echo 0 2048 linear {BYID} 0 | dmsetup create foreign")
        refused("is held by foreign")
        machine.succeed("dmsetup remove foreign")

    steps = ["step_key", "step_luks", "step_open", "step_filesystem", "step_mount", "step_folders", "step_nix"]
    with subtest("stopped after each step, then run again"):
        for step in steps:
            machine.succeed(
                "sed -E 's/^( *)(" + step + ")$/\\1\\2; exit 77/' $(readlink -f $(command -v merlin-530)) > /tmp/cut; chmod +x /tmp/cut"
            )
            rc, out = machine.execute("echo format | /tmp/cut 2>&1")
            assert rc == 77, (step, rc, out)
            out = tool(typed="format")
            assert "DONE" in out, (step, out)
            assert ("Type format" in out) == (step == "step_key"), (step, out)
            machine.succeed("mountpoint /scratch && mountpoint /nix/var/nix/builds")
            tool("remove", typed="remove")
            machine.fail(f"blkid -p -s TYPE -o value {BYID} | grep .")
            machine.fail("test -e /dev/mapper/merlin-scratch -o -e /var/lib/merlin-530")

    with subtest("the good run, as the user, with go and nix at work"):
        machine.succeed("runuser -u gluck -- sh -c 'mkdir -p ~/.cache/go-build && touch ~/.cache/go-build/mine'")
        machine.succeed("systemd-run --unit fakego bash -c 'printf go > /proc/self/comm; read -r x < <(/run/current-system/sw/bin/sleep 900)'")
        machine.succeed("systemd-run --unit fakebuild -p User=nixbld1 -p Group=nixbld sleep 900")
        machine.wait_until_succeeds("pgrep -x go && pgrep -G nixbld")
        out = machine.succeed("runuser -u gluck -- sh -c 'echo format | merlin-530 2>&1'")
        print(out)
        assert "nix builds are running" in out and "go is running" in out and "DONE" in out
        machine.succeed("test $(stat -c '%a %U' /var/lib/merlin-530/key | tr ' ' -) = 400-root")
        machine.fail("mountpoint /nix/var/nix/builds")

    with subtest("twice moves what was at work and keeps the content"):
        machine.succeed("systemctl stop fakego fakebuild; echo kept > /scratch/tmp/kept")
        out = tool()
        assert "nix builds go to /scratch now" in out and "go's cache goes to /scratch now" in out
        machine.succeed("grep kept /scratch/tmp/kept; test -e /home/gluck/.cache/go-build.old/mine")
        machine.succeed("runuser -u gluck -- touch /home/gluck/.cache/go-build/new; test -e /scratch/go-build/new")
        out = tool()
        assert "now" not in out, out

    with subtest("a nix build writes to the new disk"):
        machine.succeed(
            "nix-build --option substitute false -E 'derivation { name = \"t\"; system = builtins.currentSystem; "
            "builder = \"/bin/sh\"; args = [ \"-c\" \"pwd > $out\" ]; }' -o /tmp/r >&2; cat /tmp/r >&2; grep /nix/var/nix/builds /tmp/r"
        )

    with subtest("it comes up by itself after a restart"):
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("merlin-530.service")
        machine.succeed("grep kept /scratch/tmp/kept; mountpoint /nix/var/nix/builds")

    with subtest("a wrong key: Merlin boots, the unit fails, nothing is lost"):
        machine.succeed("cp -p /var/lib/merlin-530/key /root/key; head -c 64 /dev/urandom > /var/lib/merlin-530/key; sync")
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")
        machine.wait_until_succeeds("systemctl is-failed merlin-530")
        machine.fail("mountpoint /scratch")
        machine.succeed("runuser -u gluck -- touch /home/gluck/.cache/go-build/fallback")
        machine.succeed("cp -p /root/key /var/lib/merlin-530/key; systemctl restart merlin-530; grep kept /scratch/tmp/kept")

    with subtest("the partition is gone: Merlin boots"):
        machine.succeed("umount /nix/var/nix/builds /scratch; cryptsetup close merlin-scratch")
        machine.succeed(f"sfdisk -q --delete {disk('2330E86498DC')} 2; sync")
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")
        machine.wait_until_succeeds("systemctl is-failed merlin-530")
        machine.succeed("journalctl -b -u merlin-530 | grep 'there is no partition'")

    with subtest("undone"):
        table(disk("2330E86498DC"))
        machine.succeed("systemctl restart merlin-530; grep kept /scratch/tmp/kept")
        tool("remove", typed="no", ok=False)
        machine.succeed("grep kept /scratch/tmp/kept")
        tool("remove", typed="remove")
        machine.succeed("test -e /home/gluck/.cache/go-build/mine -a ! -L /home/gluck/.cache/go-build")
        machine.fail(f"blkid -p -s TYPE -o value {BYID} | grep .")
  '';
}
