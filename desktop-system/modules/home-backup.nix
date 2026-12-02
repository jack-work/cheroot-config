{
  flake.modules.homeManager.home-backup =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.homeBackup;
      home = config.home.homeDirectory;
      command = "restic-${cfg.repo}";
      restic = "${cfg.hush} ${command}";
      sftp = lib.escapeShellArg "sftp.command=${lib.getExe' pkgs.openssh "ssh"} -i ${home}/.ssh/fleet_ed25519 -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes ${cfg.user}@${cfg.server} -s sftp";

      excludes = pkgs.writeText "home-backup-excludes" ''
        ${home}/.cache
        ${home}/go/pkg
        ${home}/.nix-*
        ${home}/.ssh/fleet_ed25519
        ${home}/.local/share/containers
        ${home}/.local/share/pipx
        ${home}/.local/share/uv
        ${home}/.local/share/Trash
        ${home}/.local/state/nix
        ${home}/.local/state/home-manager
        ${home}/.npm
        ${home}/.bun
        ${home}/.conda
        ${home}/.terraform.d
        ${home}/.rustup
        ${home}/.cargo/registry
        ${home}/.cargo/git
        ${home}/.nuget
        ${home}/.dotnet
        ${home}/.local/state/figaro/bundled-skills
        ${home}/.config/obs-studio/logs
        ${home}/.config/net.imput.helium/*/Cache
        ${home}/.config/net.imput.helium/*/Code Cache
        ${home}/.config/net.imput.helium/*/GPUCache
        ${home}/.config/net.imput.helium/*/Service Worker/CacheStorage
        ${home}/dev/figaro-tapes/**/*.mkv
        node_modules
        .venv
        __pycache__
        .terraform
      '';

      unit = description: execs: {
        Unit = {
          Description = description;
          After = [ "network-online.target" ];
          OnFailure = [ "home-backup-failed@%n.service" ];
        };
        Service = {
          Type = "oneshot";
          ExecStart = execs;
          Nice = 19;
          IOSchedulingClass = "idle";
          CPUSchedulingPolicy = "idle";
        };
      };

      timer = description: calendar: {
        Unit.Description = description;
        Timer = {
          OnCalendar = calendar;
          RandomizedDelaySec = "1h";
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    in
    {
      options.my.homeBackup = {
        host = lib.mkOption {
          type = lib.types.str;
          description = "The restic host its snapshots and its forget policy are filed under.";
        };
        repo = lib.mkOption {
          type = lib.types.str;
          default = "gluck";
          description = "Names the hush command restic-<repo>, whose secrets.toml holds the repo password.";
        };
        server = lib.mkOption {
          type = lib.types.str;
          default = "spain";
        };
        user = lib.mkOption {
          type = lib.types.str;
          default = "gluck-backup";
        };
        hush = lib.mkOption {
          type = lib.types.str;
          description = "The hush that holds the repo password.";
        };
        keepDaily = lib.mkOption {
          type = lib.types.ints.positive;
          default = 7;
        };
        keepWeekly = lib.mkOption {
          type = lib.types.ints.positive;
          default = 4;
        };
        notify = lib.mkOption {
          type = lib.types.str;
          default = "@86e182fcf2629937d3a5928dd5701a6d";
          description = "The role a failed run is sent to.";
        };
      };

      config = {
        xdg.configFile."hush/commands/${command}/command.toml".source =
          (pkgs.formats.toml { }).generate "${command}-command.toml"
            {
              description = "restic against ${cfg.repo}'s backup repo on ${cfg.server}";
              exec = lib.getExe pkgs.restic;
              env = {
                RESTIC_REPOSITORY = "sftp:${cfg.user}@${cfg.server}:/repo";
                RESTIC_CACHE_DIR = "${home}/.cache/restic";
              };
              secrets.password = "RESTIC_PASSWORD";
            };

        systemd.user.services.home-backup = unit "restic backup of ${home} to ${cfg.server}" [
          "${restic} -o ${sftp} backup --host ${cfg.host} --tag home --retry-lock 30m --exclude-caches --exclude-larger-than 2G --exclude-file ${excludes} ${home}"
        ];
        systemd.user.timers.home-backup = timer "home-backup, nightly" "*-*-* 02:30";

        systemd.user.services.home-backup-prune = unit "forget, prune and check ${cfg.host}'s snapshots" [
          "${restic} -o ${sftp} forget --host ${cfg.host} --tag home --retry-lock 30m --keep-daily ${toString cfg.keepDaily} --keep-weekly ${toString cfg.keepWeekly} --prune"
          "${restic} -o ${sftp} check --retry-lock 30m"
        ];
        systemd.user.timers.home-backup-prune = timer "home-backup-prune, weekly" "Sun 04:00";

        systemd.user.services."home-backup-failed@" = {
          Unit.Description = "tell ${cfg.notify} that %i failed";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe config.programs.figaro.package} send ${cfg.notify} -f -- \"%i failed on ${cfg.host}; journalctl --user -u %i\"";
          };
        };
      };
    };
}
