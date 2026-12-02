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
  `my.workstation.user`, integrated Home Manager, charter's `system-desktop`
  (greetd, niri, PipeWire, fonts, tailscaled, browsers, 1Password).
- `homeConfigurations."gluck@merlin"`: the same home for isolated evaluation.
  Use the integrated Home Manager on the installed host, not a second
  standalone activation.
- No `nixosConfigurations.merlin` is exported until the hardware and boot
  files are in the repo (below).

The account is `gluck`, uid/gid 1000, home `/home/gluck`: the store gluck
hands over names that home in every aria's cwd and skill path, so keeping it
avoids rewriting them. The account has no password or key in the flake; set
the password during install.

## One Figaro daemon on the default store

Merlin's home installs `merlin-figaro` (figaro's `release` branch) and runs it
as the user unit `figaro.service` on the default directories
(`~/.config/figaro`, `~/.local/state/figaro`), behind `figaro.socket`. The
NixOS `services.figaro` daemon stays off. `restartOnSwitch` is off, so a
rebuild never restarts the fleet's daemon; upgrades are an operator step.

The store comes from gluck by a cold copy with both daemons stopped. Do not
start `figaro.service` on Merlin before that copy is in place, or it creates
an empty store where the copy has to land.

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

Until then `tests/merlin-eval.nix` builds the module without hardware and
expects exactly these two refusals:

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
