let
  flake = builtins.getFlake "path:${toString ../.}";
  lib = flake.inputs.nixpkgs.lib;
  hm = flake.homeConfigurations."gluck@merlin".config;
  system =
    (flake.inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [ flake.nixosModules.merlin ];
    }).config;
  integrated = system.home-manager.users.gluck;
  unit = integrated.systemd.user.services.figaro-commander;
  failedAssertions = map (entry: entry.message) (
    builtins.filter (entry: !entry.assertion) system.assertions
  );
  oldHosts = [
    "gluck@gluck"
    "marlowe@cheroot"
    "gluck@wsl"
  ];
  oldDerivations = builtins.listToAttrs (
    map (name: {
      inherit name;
      value = flake.homeConfigurations.${name}.activationPackage.drvPath;
    }) oldHosts
  );
  cleanOldHosts = builtins.all (
    name:
    let
      cfg = flake.homeConfigurations.${name}.config;
    in
    !(cfg.systemd.user.services ? figaro-commander) && !(cfg.home.sessionVariables ? FIGARO_STATE_DIR)
  ) oldHosts;
in
assert cleanOldHosts;
assert !(flake.nixosConfigurations ? merlin);
assert
  (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.merlin-figaro.original.ref == "release";
assert hm.home.username == "gluck" && hm.home.homeDirectory == "/home/gluck";
assert integrated.home.username == "gluck" && integrated.home.homeDirectory == "/home/gluck";
assert lib.versionAtLeast hm.programs.figaro.package.version "0.100.0";
assert !hm.programs.figaro.restartOnSwitch && !hm.systemd.user.startServices;
assert !integrated.programs.figaro.restartOnSwitch && !integrated.systemd.user.startServices;
assert !system.services.figaro.enable;
assert !(system.systemd.services ? figaro);
assert system.networking.hostName == "merlin";
assert system.users.users.gluck.uid == 1000 && system.users.groups.gluck.gid == 1000;
assert system.users.users.gluck.home == "/home/gluck" && !(system.users.users ? jack);
assert lib.getName system.users.users.gluck.shell == "bash-interactive";
assert system.programs.niri.enable && system.services.greetd.enable;
assert !system.networking.networkmanager.enable;
assert system.networking.wireless.iwd.settings.General.EnableNetworkConfiguration;
assert system.services.resolved.enable;
assert system.systemd.network.networks."20-wired".matchConfig.Driver == "r8169";
assert builtins.all (m: builtins.elem m system.boot.blacklistedKernelModules) [
  "iwlwifi"
  "iwlmvm"
];
assert lib.hasPrefix "615." system.hardware.nvidia.package.version;
assert system.hardware.nvidia.powerManagement.enable && system.hardware.graphics.enable32Bit;
assert
  system.environment.etc
    ? "nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json";
assert builtins.any (p: lib.getName p == "merlin-diag") system.environment.systemPackages;
assert !(builtins.elem "networkmanager" system.users.users.gluck.extraGroups);
assert !system.systemd.services.systemd-hibernate.enable;
assert
  integrated.home.sessionVariables.FIGARO_STATE_DIR == "/home/gluck/.local/state/figaro-merlin";
assert integrated.home.sessionVariables.FIGARO_CONFIG_DIR == "/home/gluck/.config/figaro-merlin";
assert integrated.home.sessionVariables.FIGARO_CACHE_DIR == "/home/gluck/.cache/figaro-merlin";
assert integrated.home.sessionVariables.FIGARO_RUNTIME_DIR == "\${XDG_RUNTIME_DIR}/figaro-merlin";
assert integrated.home.sessionVariables.FIGARO_NO_SELF_SPAWN == "1";
assert builtins.elem "FIGARO_ARIA" unit.Service.UnsetEnvironment;
assert builtins.elem "FIGARO_RUNTIME_DIR=%t/figaro-merlin" unit.Service.Environment;
assert builtins.elem "FIGARO_SYSTEMD_UNIT=figaro-commander.service" unit.Service.Environment;
assert integrated.home.sessionVariables.FIGARO_SYSTEMD_UNIT == "figaro-commander.service";
assert
  builtins.head unit.Service.ExecStart
  == "${lib.getExe integrated.programs.figaro.package} --angelus";
assert builtins.length failedAssertions == 2;
assert builtins.any (lib.hasInfix "root file system") failedAssertions;
assert builtins.any (lib.hasInfix "boot.loader.grub.devices") failedAssertions;
assert builtins.all (text: !(lib.hasInfix text integrated.home.activation.verifyCommanderRoot.data))
  [
    " new "
    " cast "
    " bind "
  ];
builtins.deepSeq oldDerivations {
  existingConsumerDerivations = oldDerivations;
  merlinHomeDerivation = flake.homeConfigurations."gluck@merlin".activationPackage.drvPath;
  inherit failedAssertions;
  figaroRevision = flake.inputs.merlin-figaro.rev;
  rootOwner = "user:gluck/figaro-commander.service";
  hardwareReady = false;
}
