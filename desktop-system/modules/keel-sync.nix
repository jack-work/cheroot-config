{
  flake.modules.homeManager.keel-sync =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      notify = pkgs.writeShellApplication {
        name = "keel-sync-run";
        runtimeInputs =
          with pkgs;
          [
            coreutils
            diffutils
            gh
            git
            gnugrep
            gnused
            jq
            openssh
          ]
          ++ lib.optionals (config.my.platform.os == "nixos") [ pkgs.gawk ];
        text = ''
          bin=''${KEEL_SYNC_BIN:-$HOME/dev/spain-flake/master/bin/keel-sync}
          out=''${KEEL_SYNC_OUT:-$HOME/notes/spain/keel-sync}
          state=''${XDG_STATE_HOME:-$HOME/.local/state}/keel-sync
          mkdir -p "$state"

          rc=0
          "$bin" --apply --out "$out" >"$state/last.txt" 2>&1 || rc=$?

          {
            grep -E '^  [A-Za-z0-9_.-]+ +[0-9a-f]{7}  ' "$state/last.txt" | grep -v '  current$' | sed 's/^  //; s/  */ /g'
            grep -E '^  github-only ' "$state/last.txt" | awk '{print $1, $2}'
          } | sort >"$state/lagging.new" || true
          touch "$state/lagging.txt"
          added=$(comm -13 "$state/lagging.txt" "$state/lagging.new")
          mv "$state/lagging.new" "$state/lagging.txt"

          if [ "$rc" = 0 ] && [ -z "$added" ]; then
            exit 0
          fi

          msg="keel-sync $(date +%F\ %H:%M): exit $rc"
          case $rc in
          1) msg="$msg (the tool failed; see journalctl --user -u keel-sync)" ;;
          2) msg="$msg (something diverged or needs a decision)" ;;
          esac
          if [ -n "$added" ]; then
            msg="$msg; newly lagging: $(printf '%s' "$added" | paste -sd ';' -)"
          fi
          msg="$msg; report $out/$(date +%F)/report.txt"

          if ! figaro send @96447061 -f -- "$msg"; then
            herald-keel-sync say --to gluck --from keel-sync --sender-id keel-sync "$msg" || true
          fi

          [ "$rc" = 1 ] && exit 1
          exit 0
        '';
      };
      tell = pkgs.writeShellApplication {
        name = "keel-mirror-tell";
        runtimeInputs = with pkgs; [
          coreutils
          openssh
        ];
        text = ''
          state=''${XDG_STATE_HOME:-$HOME/.local/state}/keel-mirror-tell
          mkdir -p "$state"
          touch "$state/told"
          if ! kc mirror trouble >"$state/raw"; then
            echo "keel did not answer; asked again at the next round" >&2
            exit 0
          fi
          sort -u "$state/raw" >"$state/now"
          comm -12 "$state/told" "$state/now" >"$state/kept"
          while read -r repo owner ref sha why; do
            line="$repo $owner $ref $sha $why"
            [ "$owner" != - ] || owner=@96447061
            if timeout 20 figaro send "$owner" -f -- "keel: $repo and GitHub do not agree on $ref. GitHub has ''${sha:0:12}, $why. See: kc mirror $repo" >/dev/null; then
              echo "$line" >>"$state/kept"
            fi
          done < <(comm -13 "$state/told" "$state/now")
          sort -u "$state/kept" >"$state/told"
        '';
      };
      home = config.home.homeDirectory;
    in
    {
      systemd.user.services.keel-sync = {
        Unit.Description = "keel-sync: pull GitHub-only pushes into keel, report spain's inputs against it";
        Service = {
          Type = "oneshot";
          ExecStart = "${notify}/bin/keel-sync-run";
          Environment = [
            "SSH_AUTH_SOCK=%t/gcr/ssh"
            "PATH=${home}/.nix-profile/bin:${home}/.local/state/hush/bin:/usr/bin:/bin"
          ];
        };
      };

      systemd.user.services.keel-mirror-tell = {
        Unit.Description = "tell a repository's owner once what keel did not take from GitHub";
        Service = {
          Type = "oneshot";
          ExecStart = "${tell}/bin/keel-mirror-tell";
          Environment = [
            "SSH_AUTH_SOCK=%t/gcr/ssh"
            "PATH=${home}/.nix-profile/bin:/usr/bin:/bin"
          ];
        };
      };

      systemd.user.timers.keel-mirror-tell = {
        Unit.Description = "keel-mirror-tell, every five minutes";
        Timer.OnCalendar = "*:2/5";
        Install.WantedBy = [ "timers.target" ];
      };

      systemd.user.timers.keel-sync = {
        Unit.Description = "keel-sync, daily";
        Timer = {
          OnCalendar = "daily";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
}
