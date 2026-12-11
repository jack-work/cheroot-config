# Merlin: the NixOS workstation that takes over from gluck

Merlin is a NixOS install on the same machine as gluck (CachyOS): its own ESP
(p3) and LUKS2 Btrfs (p4), dual boot. It is built to take gluck's home and
Figaro store by a cold copy and then run the fleet gluck runs today. The flake
prepares that; it does not partition a disk, install, switch either system or
copy a store.

## What the flake owns

- `nixosModules.merlin`: hostname, NVIDIA 615 with power management and the
  niri VRAM profile, standalone iwd with systemd-networkd and resolved (wired
  DHCP on r8169, Intel Wi-Fi blacklisted), `merlin-diag`, and the two
  screens, on top of `modules.nixos.workstation`.
- `modules.nixos.workstation`: the uid 1000 account named by
  `my.workstation.user` and charter's `system-desktop` (greetd, niri,
  PipeWire, fonts, tailscaled, browsers, 1Password). It carries no home.
- `homeConfigurations."gluck@merlin"`: Merlin's one home, switched as gluck
  with `home-manager switch --flake .#gluck@merlin`, no sudo.
- No `nixosConfigurations.merlin` is exported until the hardware and boot
  files are in the repo (below).

The account is `gluck`, uid/gid 1000, home `/home/gluck`: the store gluck
hands over names that home in every aria's cwd and skill path, so keeping it
avoids rewriting them. The account has no password or key in the flake; set
the password during install.

## One Figaro daemon on the default store

Merlin's home installs `merlin-figaro` (a figaro release tag) and runs it
as the user unit `figaro.service` on the default directories
(`~/.config/figaro`, `~/.local/state/figaro`), behind `figaro.socket`. The
unit comes from merlin-figaro's own home-manager module, so unit and binary
move together. The NixOS `services.figaro` daemon stays off. A home-manager
switch that changes `figaro.service` (the figaro package or anything in the
unit, PATH included) restarts it (`X-SwitchMethod=restart`). Once the daemon
already runs under this unit, that restart drains: the old daemon finishes
its running turns for up to a minute, inside the unit's 80 s stop timeout,
and CLI calls made meanwhile queue in `figaro.socket`.

The first switch onto this unit does not drain that way. A daemon started
under the older `Type=exec` unit has no watchdog and never pings. The switch
runs `daemon-reload` before its restarts, and the reload arms the new unit's
60 s watchdog against the running daemon, already overdue: it gets
`SIGQUIT` (`WatchdogSignal`) before the restart arrives, so its turns die
undrained. For that switch, stop the daemon by hand, so it drains inside the
old unit's own stop timeout, and start it after. Stop the socket too, or a
CLI call starts the daemon again under the old unit; CLI calls fail while
both are down. Run these outside `figaro.service`'s cgroup (a terminal, or
`systemd-run --user`): a figaro's own tool calls run inside it and die at
the stop.

1. Pause reviewers for that minute.
2. `systemctl --user stop figaro.socket figaro.service`
3. Remove the runtime drop-in that holds the daemon on 0.103.4, then reload:
   `rm /run/user/1000/systemd/user/figaro.service.d/90-king-0103-4.conf` and
   `systemctl --user daemon-reload`. Keep a copy of the file for rollback.
4. Switch: `home-manager switch --flake .#gluck@merlin`.
5. `systemctl --user start figaro.socket figaro.service`
6. Verify: the daemon's executable (`readlink -f /proc/<MainPID>/exe`) is
   the a004ef97a build, and
   `systemctl --user show figaro.service -p NRestarts -p Result` prints
   `NRestarts=0` and `Result=success`.
7. `rm ~/.local/bin/figaro`, the hand link to 0.103.4 ahead of the home's
   figaro on interactive PATH.

Rollback puts a 0.103 figaro back under the unit before anything starts it:
the previous generation's unit starts 0.102.5, which must never open a store
0.103 has migrated, and 0.102.5 has no refusal for a newer store.

1. Put the drop-in back:
   `/run/user/1000/systemd/user/figaro.service.d/90-king-0103-4.conf`, or
   any drop-in whose `ExecStart` is a 0.103 figaro, then
   `systemctl --user daemon-reload`.
2. Activate the previous generation (2cv8hh86): its `activate`.
3. `systemctl --user stop figaro.socket figaro.service`, then
   `systemctl --user start figaro.socket figaro.service`.
4. Check that the daemon's executable (`readlink -f /proc/<MainPID>/exe`) is
   a 0.103 build.

The store comes from gluck by a cold copy with both daemons stopped. Do not
start `figaro.service` on Merlin before that copy is in place, or it creates
an empty store where the copy has to land.

The daemon's PATH, which every tool call inherits, is gluck's order in NixOS
terms: hush shims, `~/.nix-profile/bin`, `~/.local/bin`, cargo, bun and Go
bins, then `/run/wrappers/bin` and the system profile. `SSH_AUTH_SOCK` is the
GCR agent at `%t/gcr/ssh`, as on gluck.

## The copied home

gluck's home arrives as it is, with tools built on Arch. Merlin carries what
lets them run unchanged:

- `programs.nix-ld`: the Go and other binaries in `~/go/bin` and `~/.local/bin`
  are dynamically linked against Arch's glibc (they need GLIBC_2.34 at most).
- `services.envfs`: hand-written units and scripts name `/usr/bin/ssh`,
  `/usr/bin/python3`, `/usr/bin/tailscale` and `/bin/bash`.
- Home Manager installs into the user profile (`useUserPackages = false`), so
  `~/.nix-profile/bin` exists: units and scripts name `~/.nix-profile/bin/figaro`.
- GNOME Keyring with the GCR SSH agent, unlocked by greetd's PAM: the copied
  login keyring opens if the account password matches gluck's.

Each of these is a bridge, not the end state: a unit or tool that moves into
this flake no longer needs it.

## gluck's hand units the flake now owns

- `ebacd`: on gluck a transient unit whose wrapper is gone from the store.
  Merlin runs `ebac daemon` from the flake's ebac (90911b2, the commit gluck's
  daemon was built from) with the daemon's PATH and SSH agent.
- `figaro-approvals` and `figaro-approvals-tunnel`: on gluck a hand unit
  pinned to figaro 0.77.1. Merlin serves approvals.kelliher.info from
  `figaro-approvals` (keel's figaro `lane/approvals-release`, pinned by commit:
  the approvals commits on the release line) with the placet front end from
  zanni `dist/placet`.
  The edge secret stays in `~/.config/figaro-approvals/edge-token` and comes
  with the home.

The home copy leaves out gluck's hand-written files for these units
(`~/.config/systemd/user/figaro-approvals{,-tunnel}.service` and their
`default.target.wants` links) and `~/.config/waybar/config`, which Merlin's
home declares. Any other copied file in Home Manager's way is moved aside
to `<name>.from-gluck` rather than failing the home's activation, so after
the first boot `journalctl -b -u home-manager-gluck | grep 'will be moved'`
lists what to look at.

## Spain's remote builder

Merlin takes the builder role gluck was set up for and never ran: charter's
`remote-builder-host` gives it the system user `nixremote`, whose one key is
spain's daemon key, accepted only from spain's tailnet address
(100.103.40.20) and only as `nix-daemon --stdio`. `nixremote` is not a
trusted user; paths spain signs with `spain-1` are accepted as inputs. sshd
runs for `nixremote` alone, socket-activated on Merlin's tailnet address at
port 2222 and nowhere else, and port 2222 opens on `tailscale0` to spain's
address only. The socket is free-bind, so it exists before tailscale0 has the
address and no boot order can leave sshd unbound. Port 22 stays off sshd so
Tailscale SSH can hold it: `tailscaled-set` runs `tailscale set --ssh` at
every boot and on switch, which keeps the node's login and needs no re-auth.
The tailnet policy's ssh rule (check mode, a user's own devices) decides who
may reach it. The host key is the one gluck's sshd had, so spain's pinned key
still matches.

Spain's side is a spain-flake change, not in this repo: spain-flake
`feat/remote-builder` (360af29) carried onto master, with

- the two sops entries (`nix-remote-builder-key`, fingerprint
  SHA256:PaGOdnvdomCqtt7TYAmJH+BT+6/S4EwcsiGrArj4KRA, and `nix-signing-key`,
  spain-1) carried from d3c55d3 into master's `secrets/secrets.yaml` with
  sops rather than rebased;
- the builder's `hostName` as `100.92.208.109`, not
  `gluck.tail34d120.ts.net`: Merlin keeps gluck's tailnet address when the
  node is renamed to merlin, so the entry survives the rename. The pinned
  `publicHostKey` is gluck's ed25519 host key, which Merlin takes over;
- a tailnet grant from `tag:cluster-spain` to gluck on tcp 22, and the
  policy test that denies `gluck:22` from spain turned into an accept.

It deploys after Merlin runs as gluck with sshd up. Check from spain as root:
`nix store ping --store ssh-ng://nixremote@100.92.208.109`, then a small
build with `--max-jobs 0`.

## Nightly backup

`home-backup` runs restic nightly (02:30, up to an hour late, caught up after
a missed night) into the repo the gluck backup plan made on spain:
`sftp:gluck-backup@spain:/repo`, spain's sftp-only chroot user, reached with
`~/.ssh/fleet_ed25519`, whose key spain accepts for that user from gluck's
tailnet address (Merlin keeps it). The repo password reaches restic only
through hush: the command `restic-gluck` is declared here and its
`secrets.toml` comes with the home; the hush that runs it is the one in
`~/go/bin`, the agent's own build. hush unlocks through the login keyring, so
a night with nobody logged in fails and says so.

Snapshots are filed under host `merlin`. Retention is short: 7 daily and 4
weekly, pruned and checked on Sundays. gluck's own snapshots, filed under
host `gluck`, are not touched. A failed run sends the Backend Lead role one
message.

## Containers

Docker and podman stay available as dependencies; k3s does not come over.
dockerd starts on first use of its socket, and `gluck` is not in the
`docker` group (as on gluck). Rootless podman uses `gluck`'s automatic
subordinate range, 100000:65536, the range gluck has, so a copied
`~/.local/share/containers` keeps its ownership; the cold copy leaves it out
all the same (its images pull again).

## Installer-owned hardware and storage

Generate the hardware configuration on the mounted target and review its
devices, mounts, encryption and swap before importing it. Keep raw NixOS
hardware modules outside `modules/` (import-tree loads every `.nix` there),
for example `hardware/merlin/hardware-configuration.nix` and
`hardware/merlin/boot.nix`, then add inside `modules/hosts/merlin.nix`:

```nix
flake.nixosConfigurations.merlin = inputs.nixpkgs.lib.nixosSystem {
  system = "x86_64-linux";
  modules = [
    config.flake.nixosModules.merlin
    ../../hardware/merlin/hardware-configuration.nix
    ../../hardware/merlin/boot.nix
  ];
};
```

`tests/merlin-eval.nix` builds the module without hardware and expects
exactly these two refusals, and expects none from `nixosConfigurations.merlin`
with the hardware files:

```text
The ‘fileSystems’ option does not specify your root file system.
You must set the option ‘boot.loader.grub.devices’ or 'boot.loader.grub.mirroredBoots' to make the system bootable.
```

Do not add fake devices to make a build pass. Hibernation is off; no swap or
resume device is guessed.

## Acceptance on the machine

An evaluation proves no GPU, display, login or network. On the first boot,
from a TTY: the RTX 3070 under niri on both screens, greetd login, lock, audio,
wired network, then Wi-Fi, then the fleet units. If niri fails, run
`sudo merlin-diag` and read `/boot/merlin-diag-*.txt` from gluck.

## Checks

```sh
nix eval --impure --json --expr 'import ./tests/merlin-eval.nix'
nix build .#checks.x86_64-linux.desktop-hosts-eval .#checks.x86_64-linux.kingdom-one-apply-host
```
