let
  flake = builtins.getFlake "path:${toString ../.}";
  lib = flake.inputs.nixpkgs.lib;
  hm = flake.homeConfigurations."gluck@merlin".config;
  system =
    (flake.inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [ flake.nixosModules.merlin ];
    }).config;
  sshdLines =
    prefix:
    builtins.filter (l: lib.hasPrefix prefix (lib.trim l)) (
      lib.splitString "\n" system.services.openssh.extraConfig
    );
  firewallRules = text: builtins.filter (lib.hasPrefix "iptables -") (lib.splitString "\n" text);
  unit = hm.systemd.user.services.figaro;
  fullThrottle = {
    max_children = 40;
    quota = 40;
  };
  figaroUnitShape = {
    Unit = {
      Requires = [ "figaro.socket" ];
      X-SwitchMethod = "restart";
    };
    Service = {
      ExecStart = [ "${hm.programs.figaro.package}/bin/figaro --angelus" ];
      Type = "notify";
      WatchdogSec = "60s";
      WatchdogSignal = "SIGQUIT";
      TimeoutStartSec = "600s";
      TimeoutStopSec = 80;
      KillMode = "mixed";
      RestartPreventExitStatus = "75 78";
      Sockets = "figaro.socket";
    };
  };
  renderedUnitShape = builtins.mapAttrs (
    section: expected: builtins.intersectAttrs expected unit.${section}
  ) figaroUnitShape;
  charterFigaro = flake.inputs.charter.inputs.figaro;
  sharedFigaroHome =
    (flake.inputs.flake-parts.lib.mkFlake {
      inputs = flake.inputs // {
        self = flake;
        merlin-figaro = charterFigaro;
      };
    } (flake.inputs.import-tree ../modules)).homeConfigurations."gluck@merlin";
  ebacd = hm.systemd.user.services.ebacd;
  ebacdEnvNames = map (
    e: lib.head (lib.splitString "=" (lib.removePrefix "\"" e))
  ) ebacd.Service.Environment;
  keelDoor = system.systemd.services.keel-door;
  keelDoorSocket = system.systemd.sockets.keel-door;
  approvals = hm.systemd.user.services.figaro-approvals;
  backup = hm.systemd.user.services.home-backup;
  prune = hm.systemd.user.services.home-backup-prune;
  figscope = hm.systemd.user.services.figscope;
  figscopeRoster = hm.systemd.user.services.figscope-roster;
  failover = lib.head hm.systemd.user.services.figaro-seat-failover.Service.ExecStart;
  failoverSeats = builtins.fromJSON (
    builtins.readFile (
      builtins.appendContext (lib.head (builtins.match ".* --seats ([^ ]+) .*" failover)) (
        lib.filterAttrs (n: _: lib.hasSuffix "-failover-seats.json.drv" n) (builtins.getContext failover)
      )
    )
  );
  memoryDropIn = unit: hm.xdg.dataFile."systemd/user/${unit}.d/40-memory.conf".text;
  renderedOutfit =
    name: builtins.fromTOML (builtins.readFile hm.xdg.configFile."figaro/outfits/${name}.toml".source);
  rou2OutfitModels = {
    "model/opus5-auto" = "claude-opus-5-5@auto";
    "model/sonn5-auto" = "claude-sonnet-5-5@auto";
    "model/opus56-auto" = "claude-opus-5-6@auto";
    "model/sonn56-auto" = "claude-sonnet-5-6@auto";
    "model/opus5-max" = "claude-opus-5-5@auto";
    "model/sonn5-max" = "claude-sonnet-5-5@auto";
    "model/review-sonnet" = "claude-sonnet-5-5@auto";
    "default/default_kic" = "claude-opus-5-5@auto";
    "model/opus5-kic" = "anthropic-kic/claude-opus-5-5";
    "model/opus5-kic2" = "anthropic-kic-2/claude-opus-5-5";
    "model/sonn5-kic" = "anthropic-kic/claude-sonnet-5-5";
    "model/sonn5-kic2" = "anthropic-kic-2/claude-sonnet-5-5";
  };
  renderedRou2Outfits = builtins.mapAttrs (name: _: {
    inherit (renderedOutfit name) layers;
    model = (renderedOutfit name).system.model;
  }) rou2OutfitModels;
  keelSync = hm.systemd.user.services.keel-sync;
  keelSyncPath = lib.findFirst (lib.hasPrefix "export PATH=") "" (
    lib.splitString "\n" (builtins.readFile (lib.head (lib.toList keelSync.Service.ExecStart)))
  );
  figscopePackage = hm.my.figscope.package;
  figscopeLocked = (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.figscope.locked;
  merlinFigaroLocked =
    (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.merlin-figaro.locked;
  merlinFigaroInputs =
    (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.merlin-figaro.inputs;
  keelPinsWithAllRefs = builtins.attrNames (
    lib.filterAttrs (_: node: node.locked.allRefs or false)
      (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes
  );
  approvalsLocked =
    (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.figaro-approvals.locked;
  ebacLocked = (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.ebac.locked;
  resticCommand = builtins.fromTOML (
    builtins.unsafeDiscardStringContext (
      builtins.readFile hm.xdg.configFile."hush/commands/restic-gluck/command.toml".source
    )
  );
  heavyWrapper = lib.findFirst (p: lib.getName p == "heavy") null hm.home.packages;
  daemonPath = lib.findFirst (lib.hasPrefix "PATH=") null (
    map (e: lib.removeSuffix "\"" (lib.removePrefix "\"" e)) unit.Service.Environment
  );
  failedAssertions = map (entry: entry.message) (
    builtins.filter (entry: !entry.assertion) system.assertions
  );
  webServe = system.systemd.services.figaro-web-serve;
  bootorder = installed.systemd.services.merlin-bootorder;
  kvmRecover = installed.systemd.services.merlin-kvm-recover;
  tailscale = "${system.services.tailscale.package}/bin/tailscale";
  installed = flake.nixosConfigurations.merlin.config;
  installedFailures = map (entry: entry.message) (
    builtins.filter (entry: !entry.assertion) installed.assertions
  );
  cliTools = [
    "gws"
    "rclone"
    "google-cloud-sdk"
    "deploy-span"
  ];
  oldHosts = [
    "marlowe@cheroot"
    "gluck@wsl"
  ];
  oldDerivations = builtins.listToAttrs (
    map (name: {
      inherit name;
      value = flake.homeConfigurations.${name}.activationPackage.drvPath;
    }) oldHosts
  );
  execText = u: lib.concatStringsSep " " (map toString (lib.toList (u.Service.ExecStart or [ ])));
  isTunnel =
    name: u:
    lib.hasSuffix "tunnel" name || builtins.match ".*/bin/ssh .* -[RLD] .*" (execText u) != null;
  tunnelsOf = lib.filterAttrs isTunnel;
  listed =
    u: section: key:
    lib.toList (u.${section}.${key} or [ ]);
  followsItsService =
    units: name: u:
    let
      partOf = listed u "Unit" "PartOf";
      owner = service: units.${lib.removeSuffix ".service" service} or null;
      required = builtins.filter (lib.hasSuffix ".service") (
        listed u "Unit" "Requires" ++ listed u "Unit" "BindsTo"
      );
      dependsOnTunnel =
        service:
        builtins.elem "${name}.service" (
          lib.concatMap (key: listed (owner service) "Unit" key) [
            "Requires"
            "Wants"
            "BindsTo"
            "Requisite"
            "Upholds"
          ]
          ++ listed (owner service) "Install" "WantedBy"
        );
    in
    partOf != [ ]
    && builtins.all (
      service:
      lib.hasSuffix ".service" service
      && owner service != null
      && builtins.elem service (listed u "Install" "WantedBy")
      && !(dependsOnTunnel service)
    ) partOf
    && builtins.all (service: builtins.elem service partOf) required;
  uncoupledTunnels =
    units:
    builtins.attrNames (lib.filterAttrs (name: u: !followsItsService units name u) (tunnelsOf units));
  homeUnits = hm.systemd.user.services;
  withoutUnitKey =
    key: u:
    u
    // {
      Unit = removeAttrs u.Unit [ key ];
    };
  canaryExec = "/nix/store/canary-openssh/bin/ssh -N -R 127.0.0.1:9:127.0.0.1:9 spain";
  cleanOldHosts = builtins.all (
    name:
    let
      cfg = flake.homeConfigurations.${name}.config;
    in
    !(cfg.systemd.user.services ? figaro-commander)
    && !(cfg.home.sessionVariables ? FIGARO_STATE_DIR)
    && !(cfg.systemd.user.services ? ebacd)
    && !(cfg.systemd.user.services ? figaro-approvals)
    && !(builtins.any (p: lib.getName p == "remote-builder-host-setup") cfg.home.packages)
    && !(cfg.systemd.user.services ? home-backup)
    && !(cfg.systemd.user.services ? figscope)
    && !(cfg.systemd.user.services ? figscope-roster)
    && !(builtins.any (p: builtins.elem (lib.getName p) cliTools) cfg.home.packages)
  ) oldHosts;
  niriText = cfg: cfg.xdg.configFile."niri/config.kdl".text;
  niriRules =
    text:
    flake.inputs.charter.lib.niriWindowRules {
      appId = "^keel-open$";
      inherit text;
    };
  niriHomes = lib.filterAttrs (
    _: h: h.config.xdg.configFile ? "niri/config.kdl"
  ) flake.homeConfigurations;
  niriRulesByHome = lib.mapAttrs (_: h: niriRules (niriText h.config)) niriHomes;
  merlinNiriRules = [
    niriRulesByHome."gluck@merlin"
  ];
  otherNiriRules = lib.attrValues (removeAttrs niriRulesByHome [ "gluck@merlin" ]);
  keelOpenOutput = [ ''open-on-output "DP-5"'' ];
  genericKeelOpenRule = ''
    window-rule {
        match app-id=r#"^keel-open$"#
        open-focused false
    }
  '';
  withoutGenericRule = text: builtins.replaceStrings [ genericKeelOpenRule ] [ "" ] text;
  withOutputInGenericRule =
    text:
    builtins.replaceStrings
      [ genericKeelOpenRule ]
      [
        ''
          window-rule {
              match app-id=r#"^keel-open$"#
              open-focused false
              open-on-output "DP-5"
          }
        ''
      ]
      text;
  builtinSlices = [
    "-.slice"
    "system.slice"
    "user.slice"
    "machine.slice"
    "app.slice"
    "background.slice"
    "session.slice"
  ];
  undeclaredSlices =
    units: slices: sliceOf:
    builtins.filter (
      s: s != null && !(builtins.elem s (builtinSlices ++ map (n: "${n}.slice") (builtins.attrNames slices)))
    ) (lib.mapAttrsToList (_: sliceOf) units);
  systemSlicesMissing = undeclaredSlices system.systemd.services system.systemd.slices (
    u: u.serviceConfig.Slice or null
  );
  userSlicesMissing = undeclaredSlices hm.systemd.user.services hm.systemd.user.slices (
    u: u.Service.Slice or null
  );
in
assert cleanOldHosts;
assert installedFailures == [ ];
assert
  builtins.attrNames niriHomes == [
    "gluck@merlin"
    "marlowe@cheroot"
  ];
assert builtins.all (r: r.openFocused == [ "open-focused false" ]) (
  merlinNiriRules ++ otherNiriRules
);
assert builtins.all (
  r:
  r.openOnOutput == keelOpenOutput
  && r.anyOpenOnOutput == keelOpenOutput
  && r.anyOpenFocused == [ "open-focused false" ]
) merlinNiriRules;
assert builtins.all (r: r.openOnOutput == [ ] && r.anyOpenOnOutput == [ ]) otherNiriRules;
assert builtins.all (h: (niriRules (withoutGenericRule (niriText h.config))).openFocused == [ ]) (
  lib.attrValues niriHomes
);
assert builtins.all (
  h: (niriRules (withOutputInGenericRule (niriText h.config))).anyOpenOnOutput != [ ]
) (lib.attrValues niriHomes);
assert installed.boot.loader.systemd-boot.enable && !installed.boot.loader.efi.canTouchEfiVariables;
assert installed.fileSystems."/home".neededForBoot;
assert merlinFigaroLocked.url == "ssh://git@spain/jack/figaro.git";
assert merlinFigaroLocked.ref == "refs/tags/v0.106.0";
assert merlinFigaroLocked.rev == "bf9b8d90b6a79e2c7df1ca87b2579e50503d833f";
assert merlinFigaroLocked.narHash == "sha256-Rc6S69HDLKt4dDdZe28So4mzDnU/vaR3Th3XI5CHleY=";
assert builtins.isString merlinFigaroInputs.nixpkgs;
assert hm.programs.figaro.package.outPath == "/nix/store/jhy88151x8phpzkfxl90lk9jw991m5cm-figaro-0.106.0";
assert hm.home.username == "gluck" && hm.home.homeDirectory == "/home/gluck";
assert
  let
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    wrappedTmux = flake.inputs.charter.lib.wrapApp "tmux" pkgs;
    plainTmux = pkgs.tmux;
    installedPackages = map (p: p.outPath) hm.home.packages;
  in
  builtins.elem wrappedTmux.outPath installedPackages
  && !builtins.elem plainTmux.outPath installedPackages
  && !(hm.xdg.configFile ? "tmux/tmux.conf")
  && !(hm.home.activation ? cloneTpm);
assert lib.versionAtLeast hm.programs.figaro.package.version "0.106.0";
assert
  let
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    installedPackages = map (p: p.outPath) hm.home.packages;
    bashInit = hm.programs.bash.initExtra;
    gitWithIdentity = flake.inputs.charter.lib.wrapAppWith "git" pkgs {
      settings = {
        user = {
          name = "gluck";
          email = "gluck@kelliher.info";
        };
        init.defaultBranch = "master";
      };
    };
  in
  builtins.all (p: builtins.elem p.outPath installedPackages) [
    (flake.inputs.charter.lib.wrapApp "starship" pkgs)
    (flake.inputs.charter.lib.wrapApp "direnv" pkgs)
    gitWithIdentity
    pkgs.delta
  ]
  && hm.my.git.package.outPath == gitWithIdentity.outPath
  && !builtins.any (p: builtins.elem p.outPath installedPackages) [
    pkgs.starship
    pkgs.git
    pkgs.direnv
  ]
  && !hm.programs.starship.enable
  && !hm.programs.git.enable
  && !hm.programs.delta.enable
  && !hm.programs.direnv.enable
  && !(hm.xdg.configFile ? "starship.toml")
  && !(hm.xdg.configFile ? "git/config")
  && !(hm.xdg.configFile ? "direnv/lib/hm-nix-direnv.sh")
  && lib.hasInfix ''eval "$(starship init bash --print-full-init)"'' bashInit
  && lib.hasInfix ''eval "$(direnv hook bash)"'' bashInit
  && !lib.hasInfix "/bin/starship init" bashInit
  && !lib.hasInfix "/bin/direnv hook" bashInit;
assert
  let
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    installedPackages = map (p: p.outPath) hm.home.packages;
    wrapped = name: (flake.inputs.charter.lib.wrapApp name pkgs).outPath;
  in
  builtins.all (p: builtins.elem p installedPackages) [
    (wrapped "alacritty")
    (wrapped "rofi")
    (wrapped "mako")
    flake.inputs.charter.packages.x86_64-linux.mako-term.outPath
  ]
  && !builtins.any (p: builtins.elem p.outPath installedPackages) [
    pkgs.alacritty
    pkgs.rofi
    pkgs.mako
  ]
  && !(hm.xdg.configFile ? "alacritty/alacritty.toml")
  && !(hm.xdg.configFile ? "rofi/config.rasi")
  && !(hm.xdg.configFile ? "rofi/kanagawa.rasi")
  && !(hm.xdg.configFile ? "mako/config")
  && hm.home.file.".config/mako/mako-term.sh".executable
  && !(hm.systemd.user.services ? mako)
  && lib.hasInfix "spawn-at-startup \"mako\"" hm.xdg.configFile."niri/config.kdl".text
  && lib.hasInfix "spawn \"rofi\"" hm.xdg.configFile."niri/config.kdl".text
  && lib.hasInfix "spawn \"alacritty\"" hm.xdg.configFile."niri/config.kdl".text;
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
assert builtins.any (p: lib.getName p == "efibootmgr") system.environment.systemPackages;
assert system.hardware.bluetooth.enable && system.hardware.bluetooth.powerOnBoot;
assert installed.programs._1password.enable && installed.programs._1password-gui.enable;
assert builtins.elem "gluck" installed.programs._1password-gui.polkitPolicyOwners;
assert installed.nixpkgs.config.allowUnfree;
assert installed.security.wrappers ? op;
assert
  let
    u = hm.systemd.user.services."1password";
  in
  u.Unit.PartOf == [ "graphical-session.target" ]
  && u.Install.WantedBy == [ "graphical-session.target" ]
  && lib.toList u.Service.ExecStart == [ "/run/current-system/sw/bin/1password --silent" ];
assert hm.home.activation ? dropOptOnePasswordAutostart;
assert builtins.elem installed.programs._1password-gui.package installed.environment.systemPackages;
assert !(lib.any (lib.hasInfix "/opt/") (lib.toList hm.systemd.user.services."1password".Service.ExecStart));
assert installed.hardware.enableRedistributableFirmware;
assert builtins.any (p: lib.getName p == "bluez") system.environment.systemPackages;
assert system.systemd.services ? bluetooth;
assert bootorder.serviceConfig.Type == "oneshot" && bootorder.wantedBy == [ "multi-user.target" ];
assert bootorder.unitConfig.RequiresMountsFor == "/boot";
assert bootorder.unitConfig.ConditionPathIsMountPoint == "/sys/firmware/efi/efivars";
assert lib.hasSuffix "-merlin-bootorder/bin/merlin-bootorder" bootorder.serviceConfig.ExecStart;
assert !(system.systemd.services ? merlin-bootorder);
assert kvmRecover.serviceConfig.Type == "oneshot" && kvmRecover.wantedBy == [ ];
assert !(kvmRecover.serviceConfig ? RemainAfterExit);
assert lib.hasSuffix "-merlin-kvm-recover/bin/merlin-kvm-recover"
  kvmRecover.serviceConfig.ExecStart;
assert
  installed.security.polkit.extraConfig == ''
    polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "merlin-kvm-recover.service" &&
            action.lookup("verb") == "start" &&
            subject.user == "gluck") {
            return polkit.Result.YES;
        }
    });
  '';
assert lib.hasInfix ''
  ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="1a40", ATTR{idProduct}=="0101", ATTR{power/control}="on"
'' installed.services.udev.extraRules;
assert !(builtins.elem "networkmanager" system.users.users.gluck.extraGroups);
assert !system.systemd.services.systemd-hibernate.enable;
assert !(hm.systemd.user.services ? figaro-commander);
assert builtins.all (name: !(hm.home.sessionVariables ? ${name})) [
  "FIGARO_STATE_DIR"
  "FIGARO_CONFIG_DIR"
  "FIGARO_CACHE_DIR"
  "FIGARO_RUNTIME_DIR"
  "FIGARO_CONFIG_BASE"
];
assert hm.home.sessionVariables.FIGARO_NO_SELF_SPAWN == "1";
assert builtins.all (
  d: lib.hasPrefix "${flake.inputs.merlin-figaro}/" d.file
) flake.homeConfigurations."gluck@merlin".options.programs.figaro.daemon.enable.declarationPositions;
assert builtins.all (
  d: lib.hasPrefix "${charterFigaro}/" d.file
) sharedFigaroHome.options.programs.figaro.daemon.enable.declarationPositions;
assert
  sharedFigaroHome.config.systemd.user.services.figaro.Service.ExecStart == [
    "${sharedFigaroHome.config.programs.figaro.package}/bin/figaro --angelus"
  ];
assert lib.hasSuffix "-home-manager-generation.drv" sharedFigaroHome.activationPackage.drvPath;
assert hm.programs.figaro.outfits == { } && !(hm.xdg.dataFile ? "figaro/base");
assert lib.assertMsg (
  renderedRou2Outfits == builtins.mapAttrs (_: model: {
    layers = [
      "house"
      "via-rou2"
    ];
    inherit model;
  }) rou2OutfitModels
) "rou2 outfits are not rou2OutfitModels: ${builtins.toJSON renderedRou2Outfits}";
assert lib.assertMsg (
  renderedOutfit "default/default-copilot" == {
    layers = [
      "house"
      "via-copilot"
    ];
    system = {
      eager_tool_streaming = true;
      ttl = "7d";
      model = "claude-opus-5.6";
    };
  }
) "default-copilot is not Opus 5.6 through copilot: ${builtins.toJSON (renderedOutfit "default/default-copilot")}";
assert lib.assertMsg (
  builtins.all (r: builtins.all (o: builtins.elem o r.outfits) [ "opus5-auto" "sonn5-auto" "sonn5-kic2" ]) (
    builtins.attrValues hm.my.roles.roles
  )
) "a Merlin role does not grant opus5-auto, sonn5-auto and sonn5-kic2: ${
  builtins.toJSON (builtins.mapAttrs (_: r: r.outfits) hm.my.roles.roles)
}";
assert lib.assertMsg (
  builtins.mapAttrs (_: r: lib.filterAttrs (_: v: v != null) r.fanout) hm.my.roles.roles
  == {
    backend-knight = fullThrottle;
    backend-lead = { };
    backend-strategist = fullThrottle;
    central-command = { };
    edge-engineer = fullThrottle;
    figaro-knight = fullThrottle;
    figaro-lead = { };
    figaro-strategist = fullThrottle;
    frontend-knight = fullThrottle;
    frontend-lead = { };
    frontend-strategist = fullThrottle;
    inspector = fullThrottle;
  }
) "Merlin role fan-out is not the live forms' 40 and 40 on the full-throttle seats, unmanaged elsewhere: ${
  builtins.toJSON (builtins.mapAttrs (_: r: r.fanout) hm.my.roles.roles)
}";
assert lib.assertMsg (
  renderedUnitShape == figaroUnitShape
) "figaro.service is not figaroUnitShape: ${builtins.toJSON renderedUnitShape}";
assert hm.systemd.user.sockets.figaro.Unit.X-SwitchMethod == "keep-old";
assert builtins.elem ''"FIGARO_CONFIG_DIR=${hm.xdg.configHome}/figaro"'' unit.Service.Environment;
assert builtins.elem ''"FIGARO_RUNTIME_DIR=%t/figaro"'' unit.Service.Environment;
assert builtins.elem ''"FIGARO_NO_SELF_SPAWN=1"'' unit.Service.Environment;
assert !builtins.any (lib.hasInfix "FIGARO_CONFIG_BASE=") unit.Service.Environment;
assert hm.my.figaro.package == hm.programs.figaro.package;
assert builtins.all (p: p == hm.programs.figaro.package) (
  builtins.filter (p: lib.getName p == "figaro") hm.home.packages
);
assert builtins.any (lib.hasInfix "SSH_AUTH_SOCK=%t/gcr/ssh") unit.Service.Environment;
assert builtins.any (
  e: lib.hasInfix "PATH=%h/.local/state/hush/bin:" e && lib.hasInfix ":/run/current-system/sw/bin" e
) unit.Service.Environment;
assert builtins.all (name: builtins.any (p: lib.getName p == name) hm.home.packages) cliTools;
assert builtins.any (p: lib.getName p == "bind" && p.outputName == "dnsutils") hm.home.packages;
assert builtins.any (p: lib.getName p == "libnotify") hm.home.packages;
assert lib.hasInfix "-gawk-" keelSyncPath;
assert
  (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.gws.locked.rev
  == "8e945eed02a8230af122ec6247cc218d28c1f1ce";
assert
  (builtins.fromJSON (builtins.readFile ../flake.lock)).nodes.deploy-span-src.locked.rev
  == "4e686747bab1b98a56e2b309c70db09eba8c8c35";
assert figscopeLocked.rev == "8edd1461d7260e47d9559327b37a0f2597fdf56f";
assert figscopeLocked.ref == "refs/tags/v0.12.1";
assert figscopePackage.version == "0.12.1";
assert
  figscope.Service.ExecStart == [
    "${figscopePackage}/bin/figscope -listen 127.0.0.1:4380 -otlp-http 127.0.0.1:4318 -otlp-grpc 127.0.0.1:4317 -tail %h/.local/state/figaro -tail-signals traces -forward https://scope-ingest.kelliher.info -forward-token-cmd '%h/go/bin/hush oauth get figscope-drop' -pager-alert-cmd \"%h/.nix-profile/bin/figaro send -f --id @ee927149 --stdin\" -db-budget-mb 256"
  ];
assert !hm.services.figscope.enable;
assert
  figscopeRoster.Service.ExecStart == [
    "${figscopePackage}/bin/figscope roster -figaro %h/.nix-profile/bin/figaro -otlp http://127.0.0.1:4318 -every 60s"
  ];
assert figscopeRoster.Service.MemoryMax == "128M";
assert figscope.Service.Environment == [ "STATE_DIRECTORY=%h/.local/state/figscope" ];
assert figscope.Service.Restart == "on-failure" && figscope.Service.RestartSec == 5;
assert figscope.Service.MemoryHigh == "512M" && figscope.Service.MemoryMax == "1G" && figscope.Service.Nice == 5;
assert figscope.Install.WantedBy == [ "default.target" ];
assert memoryDropIn "figaro.service" == "[Service]\nMemoryHigh=infinity\nMemoryMax=26G\n";
assert lib.hasSuffix
  "/user@%U.service/app.slice/figaro.service 18G 22G 26G @86e182fcf2629937d3a5928dd5701a6d"
  (toString hm.systemd.user.services.figaro-memory-warn.Service.ExecStart);
assert memoryDropIn "fleet-heavy.slice" == "[Slice]\nMemoryHigh=20G\nMemoryMax=22G\n";
assert
  hm.xdg.dataFile."systemd/user/fleet-heavy.slice".text
  == "[Slice]\nCPUWeight=20\nIOWeight=20\n\n[Unit]\nDescription=Fleet heavy jobs (builds, tests, VMs, browsers), low CPU weight so the desktop and daemon stay responsive\n";
# sd-switch merges drop-ins under .config/systemd/user into the unit, and a changed figaro.service
# restarts the daemon. Under .local/share only systemd reads them, so a new limit is a daemon-reload.
assert !(unit.Service ? MemoryHigh) && !(unit.Service ? MemoryMax);
assert
  !builtins.any (
    n:
    lib.hasPrefix "systemd/user/figaro.service.d" n || lib.hasPrefix "systemd/user/fleet-heavy.slice" n
  ) (builtins.attrNames hm.xdg.configFile);
assert !(builtins.any (p: lib.getName p == "figscope") hm.home.packages);
assert builtins.elem hm.programs.figaro.package hm.home.packages;
assert system.programs.nix-ld.enable && system.services.envfs.enable;
assert
  system.services.gnome.gcr-ssh-agent.enable
  && system.security.pam.services.greetd.enableGnomeKeyring;
assert !(system ? home-manager) && !(installed ? home-manager);
assert !(installed.systemd.services ? home-manager-gluck);
assert !(installed.systemd.services ? hush);
assert !hm.submoduleSupport.enable;
assert builtins.any (p: lib.getName p == "home-manager") hm.home.packages;
assert hm.home.uid == installed.users.users.gluck.uid;
assert hm.nix.package.outPath == installed.nix.package.outPath;
assert hm.i18n.glibcLocales.outPath == installed.i18n.glibcLocales.outPath;
assert builtins.all (name: hm.systemd.user.services ? ${name}) [
  "figaro-endpoint-tunnel"
  "figaro-forms-bridge"
  "figaro-forms-bridge-tunnel"
  "keel-sync"
  "keel-mirror-tell"
  "ebacd"
  "figaro-approvals"
  "figaro-approvals-tunnel"
];
assert !(hm.systemd.user.services ? keel-door);
assert !(hm.systemd.user.services ? keel-tasks);
assert keelDoorSocket.listenStreams == [ "/run/kweb-ebac/threads.sock" ];
assert keelDoorSocket.socketConfig.SocketUser == "keel-door" && keelDoorSocket.socketConfig.SocketMode == "0600";
assert lib.hasSuffix "setfacl -m u:gluck:rw /run/kweb-ebac/threads.sock" keelDoorSocket.socketConfig.ExecStartPost;
assert removeAttrs keelDoor.environment [ "PATH" ] == {
  KEEL_DOOR_SOCKET = "/run/kweb-ebac/threads.sock";
  KEEL_DOOR_BASE = "https://keel.kelliher.info";
  KEEL_DOOR_CLIENT_ID = "ebac";
  KEEL_DOOR_TOKEN_URL = "https://auth.kelliher.info/api/oidc/token";
  KEEL_DOOR_REPOS = "jack-cs7641-notes,jack-scratch,jack-captains-log-entries,boxes-cs7641-notes,jack-figaro,jack-zanni,jack-hush,jack-kingdom,jack-cheroot-config";
};
assert lib.assertMsg (
  !(builtins.elem "jack-spain-flake" system.my.keelDoor.system.repos)
) "keel-door forwards jack-spain-flake: spain-flake stays out of ebac's keel reads";
assert keelDoor.serviceConfig.User == "keel-door" && keelDoor.serviceConfig.UMask == "0077";
assert keelDoor.serviceConfig.LoadCredentialEncrypted == [ "client-secret:/etc/credstore.encrypted/keel-door-client-secret" ];
assert dirOf hm.my.keelDoor.socket == installed.my.keelDoor.directory;
assert
  builtins.filter (lib.hasInfix "/run/kweb-ebac") installed.systemd.tmpfiles.rules
  == [ "d /run/kweb-ebac 0755 root root -" ];
assert keelDoor.serviceConfig.LimitCORE == 0 && keelDoor.serviceConfig.MemoryMax == "512M";
assert !(builtins.any (lib.hasPrefix "EBAC_KEEL_SOCKET=") ebacd.Service.Environment);
assert tunnelsOf homeUnits != { };
assert lib.assertMsg (
  uncoupledTunnels homeUnits == [ ]
) "tunnels that do not follow their service: ${toString (uncoupledTunnels homeUnits)}";
assert builtins.all (
  name:
  let
    u = homeUnits.${name};
  in
  uncoupledTunnels (homeUnits // { ${name} = withoutUnitKey "PartOf" u; }) == [ name ]
  &&
    uncoupledTunnels (
      homeUnits
      // {
        ${name} = u // {
          Install.WantedBy = [ "default.target" ];
        };
      }
    ) == [ name ]
) (builtins.attrNames (tunnelsOf homeUnits));
assert
  uncoupledTunnels (
    homeUnits
    // {
      figaro-canary-tunnel = {
        Unit.After = [ "network-online.target" ];
        Service.ExecStart = canaryExec;
        Install.WantedBy = [ "default.target" ];
      };
      figaro-canary-forward = {
        Service.ExecStart = canaryExec;
        Install.WantedBy = [ "default.target" ];
      };
      figaro-canary-relay-tunnel = {
        Service.ExecStart = "/nix/store/canary-autossh/bin/autossh";
        Install.WantedBy = [ "default.target" ];
      };
    }
  ) == [
    "figaro-canary-forward"
    "figaro-canary-relay-tunnel"
    "figaro-canary-tunnel"
  ];
assert
  uncoupledTunnels (
    homeUnits
    // {
      figaro-approvals = homeUnits.figaro-approvals // {
        Unit = homeUnits.figaro-approvals.Unit // {
          Wants = [ "figaro-approvals-tunnel.service" ];
        };
      };
    }
  ) == [ "figaro-approvals-tunnel" ];
assert !(hm.systemd.user.services ? figaro-web-serve);
assert webServe.serviceConfig.Type == "oneshot" && webServe.serviceConfig.RemainAfterExit;
assert
  webServe.serviceConfig.ExecStart
  == "${tailscale} serve --bg --https=7445 unix:/run/user/1000/figaro/web.sock";
assert webServe.serviceConfig.ExecStop == "${tailscale} serve --https=7445 off";
assert webServe.serviceConfig.ExecStartPre == "${tailscale} wait --timeout=60s";
assert webServe.serviceConfig.TimeoutStartSec == "90s";
assert webServe.requires == [ "tailscaled.service" ] && webServe.after == [ "tailscaled.service" ];
assert webServe.wantedBy == [ "multi-user.target" ];
assert ebacd.Service.ExecStart == [ "${hm.my.ebac.package}/bin/ebac daemon" ];
assert lib.length ebacd.Service.ExecStartPre == 2;
assert lib.hasSuffix "/bin/ebacd-trust-guard" (lib.head ebacd.Service.ExecStartPre);
assert lib.last ebacd.Service.ExecStartPre == lib.getExe hm.my.ebac.discloseGate;
assert hm.my.ebac.daemon.trustedConfigSha256 != null;
assert builtins.elem "NO_COLOR" ebacdEnvNames && builtins.elem "PATH" ebacdEnvNames;
assert lib.assertMsg (
  !(builtins.elem "EBAC_ROU2_KEY" ebacdEnvNames)
) "ebacd names EBAC_ROU2_KEY, which ebac stopped reading at eb4c14b: the relay key is EBAC_RELAY_KEY";
assert lib.assertMsg (
  builtins.elem "EBAC_RELAY_KEY" ebacdEnvNames -> builtins.elem "EBAC_GHE_SOCKET" ebacdEnvNames
) "ebacd names EBAC_RELAY_KEY without EBAC_GHE_SOCKET: the relay key serves only the GHE relay adapter";
assert hm.my.ebac.operator.outPath != hm.my.ebac.package.outPath;
assert builtins.elem hm.my.ebac.operator hm.home.packages;
assert !(builtins.elem hm.my.ebac.package hm.home.packages);
assert lib.hasInfix "[[ $aria =~ ^[0-9a-f]{32}$ ]]" hm.my.ebac.operator.text;
assert lib.hasInfix
  (builtins.unsafeDiscardStringContext "exec ${lib.getExe hm.my.ebac.package} --caller=\"$claim\" \"$@\"")
  (builtins.unsafeDiscardStringContext hm.my.ebac.operator.text);
assert ebacd.Service.Restart == "always";
assert hm.home.activation.stopEbacGhCacheStopgap.after == [ "writeBoundary" ];
assert lib.hasInfix "/bin/systemctl --user stop ebac-gh-cache-stopgap.timer\n" hm.home.activation.stopEbacGhCacheStopgap.data;
assert daemonPath != null && builtins.elem daemonPath ebacd.Service.Environment;
assert builtins.all (e: builtins.elem e ebacd.Service.Environment) [
  "SSH_AUTH_SOCK=%t/gcr/ssh"
  "FIGARO_NO_SELF_SPAWN=1"
];
assert
  ebacLocked.url == "ssh://git@spain/jack/ebac.git"
  && ebacLocked.ref == "refs/scratch/lane/ebac-next";
assert lib.assertMsg (keelPinsWithAllRefs == [ ])
  "allRefs fetches tips only, so an older commit does not come from an empty cache: ${toString keelPinsWithAllRefs}";
assert ebacLocked.rev == "368df57efcdf69e2218bb091428b0f67f3b55e8b";
assert ebacLocked.narHash == "sha256-PKfm+C1ABrowxMYauIPu3ysJNUBXwcMCZiQkv1qo9iw=";
assert lib.hasSuffix "-368df57" hm.my.ebac.package.name;
assert approvalsLocked.url == "ssh://git@spain/jack/approvals.git";
assert approvalsLocked.rev == "b8e298c4169f7e4731e0db7039f7d99dee2eb0fb";
assert approvalsLocked.ref == "refs/heads/main";
assert lib.versionAtLeast hm.my.figaroApprovals.package.version "0.1.0";
assert lib.hasPrefix
  "${hm.my.figaroApprovals.package}/bin/figaro-approvals serve --listen 127.0.0.1:7482 "
  (builtins.head approvals.Service.ExecStart);
assert lib.hasInfix "--forms @96447061 " (builtins.head approvals.Service.ExecStart);
assert lib.hasSuffix "--spa-dir ${flake.inputs.placet}" (builtins.head approvals.Service.ExecStart);
assert approvals.Service.LoadCredential == "edge:%h/.config/figaro-approvals/edge-token";
assert builtins.all (u: u.Service.ProtectSystem == "strict" && u.Service.ProtectHome == "read-only") [
  approvals
  hm.systemd.user.services.figaro-forms-bridge
];
assert lib.hasSuffix "-R 127.0.0.1:7482:127.0.0.1:7482 spain" (
  builtins.head hm.systemd.user.services.figaro-approvals-tunnel.Service.ExecStart
);
assert builtins.all (
  name: !(lib.hasInfix "/usr/bin/" (toString hm.systemd.user.services.${name}.Service.ExecStart))
) (builtins.attrNames hm.systemd.user.services);
assert
  system.services.openssh.enable
  && !system.services.openssh.openFirewall
  && system.services.openssh.settings.AllowUsers == [ "nixremote" ]
  && !system.services.openssh.settings.PasswordAuthentication
  && !system.services.openssh.settings.KbdInteractiveAuthentication
  && system.services.openssh.settings.PermitRootLogin == "no";
assert system.services.openssh.ports == [ ];
assert sshdLines "Port " == [ ];
assert sshdLines "ListenAddress" == [ "ListenAddress 100.92.208.109:2222" ];
assert sshdLines "Match" == [ ];
assert !(lib.hasInfix "PasswordAuthentication" system.services.openssh.extraConfig);
assert !(lib.hasInfix "KbdInteractiveAuthentication" system.services.openssh.extraConfig);
assert !(lib.hasInfix "PermitRootLogin" system.services.openssh.extraConfig);
assert system.services.openssh.startWhenNeeded && !(system.systemd.services ? sshd);
assert system.systemd.sockets.sshd.socketConfig.ListenStream == [ "100.92.208.109:2222" ];
assert system.systemd.sockets.sshd.socketConfig.FreeBind;
assert
  builtins.attrNames (
    lib.filterAttrs (
      _: user: user.openssh.authorizedKeys.keys != [ ] || user.openssh.authorizedKeys.keyFiles != [ ]
    ) system.users.users
  ) == [ "nixremote" ];
assert system.services.tailscale.enable && system.services.tailscale.authKeyFile == null;
assert system.services.tailscale.extraSetFlags == [ "--ssh" ];
assert system.systemd.services.tailscaled-set.script == "${tailscale} set --ssh\n";
assert builtins.elem "multi-user.target" system.systemd.services.tailscaled-set.wantedBy;
assert system.networking.firewall.allowedTCPPortRanges == [ ];
assert builtins.all (i: i.allowedTCPPorts == [ ] && i.allowedTCPPortRanges == [ ]) (
  builtins.attrValues system.networking.firewall.interfaces
);
assert system.users.users.nixremote.isSystemUser;
assert
  system.users.users.nixremote.openssh.authorizedKeys.keys == [
    ''restrict,from="100.103.40.20",command="/run/current-system/sw/bin/nix-daemon --stdio" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIH5ozXOcnYVTNKRnp6bO7ywYhsuimKYDOg+3yOND2qC spain nix-daemon -> gluck nixremote''
  ];
assert !(builtins.elem "nixremote" system.nix.settings.trusted-users);
assert
  !(builtins.any (lib.hasPrefix "spain-1:") (
    system.nix.settings.trusted-public-keys ++ system.nix.settings.extra-trusted-public-keys
  ));
assert
  firewallRules system.networking.firewall.extraCommands == [
    "iptables -A nixos-fw -i tailscale0 -s 100.103.40.20 -p tcp --dport 2222 -j nixos-fw-accept"
  ];
assert
  firewallRules system.networking.firewall.extraStopCommands == [
    "iptables -D nixos-fw -i tailscale0 -s 100.103.40.20 -p tcp --dport 2222 -j nixos-fw-accept 2>/dev/null || true"
  ];
assert system.networking.firewall.allowedTCPPorts == [ ];
assert system.systemd.services.nix-daemon.serviceConfig.CPUWeight == 20;
assert lib.assertMsg (systemSlicesMissing == [ ])
  "system units name slices nothing declares: ${toString systemSlicesMissing}";
assert lib.assertMsg (userSlicesMissing == [ ])
  "user units name slices nothing declares: ${toString userSlicesMissing}";
assert resticCommand.env.RESTIC_REPOSITORY == "sftp:gluck-backup@spain:/repo";
assert resticCommand.secrets.password == "RESTIC_PASSWORD";
assert lib.hasPrefix "%h/go/bin/hush restic-gluck -o 'sftp.command=" (
  builtins.head backup.Service.ExecStart
);
assert lib.hasInfix " backup --host merlin --tag home " (builtins.head backup.Service.ExecStart);
assert lib.hasInfix "-i /home/gluck/.ssh/fleet_ed25519 -o IdentitiesOnly=yes -o IdentityAgent=none"
  (builtins.head backup.Service.ExecStart);
assert lib.hasInfix
  " forget --host merlin --tag home --retry-lock 30m --keep-daily 7 --keep-weekly 4 --prune"
  (builtins.head prune.Service.ExecStart);
assert !(hm.xdg.configFile ? "figaro/credo.md");
assert lib.hasInfix "/credo.md" hm.home.activation.copyFigaroCredo.data;
assert hm.systemd.user.timers.home-backup.Timer.OnCalendar == "*-*-* 02:30";
assert hm.systemd.user.timers.home-backup.Timer.Persistent;
assert hm.systemd.user.timers.home-backup-prune.Timer.OnCalendar == "Sun 04:00";
assert hm.systemd.user.timers.dad-net.Timer.OnCalendar == "Sun 09:30";
assert hm.systemd.user.timers.dad-net.Timer.Persistent;
assert hm.systemd.user.timers.dad-net.Install.WantedBy == [ "timers.target" ];
assert backup.Unit.OnFailure == [ "home-backup-failed@%n.service" ];
assert system.virtualisation.docker.enable && !system.virtualisation.docker.enableOnBoot;
assert system.virtualisation.podman.enable && !system.virtualisation.podman.dockerCompat;
assert !system.services.k3s.enable;
assert system.users.users.gluck.autoSubUidGidRange;
assert !(builtins.elem "docker" system.users.users.gluck.extraGroups);
assert lib.hasInfix " run --act --seats " failover;
assert failoverSeats.routes == [ "opus56-ant" "opus56-auto" "opus5-kic" ];
assert
  map (s: "${s.name} ${s.form}") failoverSeats.seats == [
    "King of Spain @96447061"
    "Edge Engineer @460d7227d652f5af0603f96290376b01"
    "Backend Knight @4f6f262b6205e70f7e27a38440872c40"
    "Backend Lead @86e182fcf2629937d3a5928dd5701a6d"
    "Backend Strategist @db5727fe69feb38e67959086ecabcad3"
    "Figaro Knight @563062e9582afc2589b4379f9ee8ad63"
    "Figaro Engineer @ee9271497f3823d7f50922bec4899818"
    "Figaro Strategist @5940d8060feee07aa39a076965e2ed1a"
    "Frontend Knight @62c5c9bf8794ec5b8d1d00d05dd26c69"
    "Frontend Lead @174f1c5bfcf0e42ee7d94d11b2d69df4"
    "Frontend Strategist @581b64cf67e173c530197a6c77f383f9"
    "Inspector @a9243cc34e95162e82f0f51c06ef7eb4"
    "Herald @2c1645942f894dd40d9dfcfb97619c58"
    "Keel Answerer @d8eb75dc5ddc3adaf3f1a18eece4c788"
  ];
assert
  failoverSeats.second_readers == map (i: (builtins.elemAt failoverSeats.seats i).form) [ 1 3 ];
assert map (s: s.name) (builtins.filter (s: s.quiet or false) failoverSeats.seats) == [ "Edge Engineer" ];
assert (builtins.elemAt failoverSeats.seats 1).tell == [ (builtins.elemAt failoverSeats.seats 2).form ];
assert heavyWrapper != null;
assert
  toString hm.home.file.".local/share/king-of-spain/heavy".source == "${heavyWrapper}/bin/heavy";
assert installed.systemd.user.settings.Manager.DefaultIOAccounting == "yes";
assert installed.systemd.user.settings.Manager.DefaultLimitCORE == "0";
assert
  installed.systemd.coredump.settings.Coredump == {
    ProcessSizeMax = "1G";
    ExternalSizeMax = "1G";
    MaxUse = "4G";
  };
assert installed.systemd.services.nix-daemon.serviceConfig.LimitCORE == 0;
assert !(installed.systemd.services.nix-daemon.serviceConfig ? MemoryHigh);
assert installed.systemd.services.nix-daemon.serviceConfig.MemoryMax == "8G";
assert installed.systemd.services.nix-daemon.serviceConfig.OOMPolicy == "continue";
assert installed.services.earlyoom.enable && installed.services.earlyoom.freeMemThreshold == 5;
assert builtins.length failedAssertions == 2;
assert builtins.any (lib.hasInfix "root file system") failedAssertions;
assert builtins.any (lib.hasInfix "boot.loader.grub.devices") failedAssertions;
builtins.deepSeq oldDerivations {
  existingConsumerDerivations = oldDerivations;
  merlinHomeDerivation = flake.homeConfigurations."gluck@merlin".activationPackage.drvPath;
  inherit failedAssertions;
  figaroRevision = flake.inputs.merlin-figaro.rev;
  daemon = "user:gluck/figaro.service";
  hardwareReady = true;
}
