#!/usr/bin/env bash
set -euo pipefail

wrapper_conf=${1:?usage: tmux-wrapper.sh <path to the wrapper tmux.conf>}

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home TMUX_TMPDIR=$work/sock
mkdir -p "$HOME/.tmux" "$TMUX_TMPDIR"
unset TMUX XDG_CONFIG_HOME XDG_DATA_HOME XDG_RUNTIME_DIR

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

mkfifo "$work/hold"
tmux -L check -C new-session -s check <"$work/hold" >"$work/control.out" 2>"$work/control.err" &
client=$!
exec 3>"$work/hold"

for _ in $(seq 200); do
    tmux -L check has-session 2>/dev/null && break
    sleep 0.1
done
tmux -L check has-session || fail "the server did not start"

t() { tmux -L check "$@"; }

t show-options -g >"$work/options"
t show-options -s >"$work/server-options"
t show-window-options -g >"$work/window-options"
t list-keys >"$work/keys"
t run-shell 'for tool in tmux sesh fzf git; do command -v $tool; done' >"$work/tools" 2>&1
run_plugins() {
    local socket plugin
    socket=$(t display-message -p '#{socket_path}')
    grep -E '^run-shell /nix/store/' "$wrapper_conf" | sed 's/^run-shell //' | while read -r plugin; do
        TMUX="$socket,0,0" "$plugin" 2>&1 || true
    done
}
run_plugins >"$work/plugin-output"
t source-file -F '#{config_files}' >"$work/reload" 2>&1 || fail "reloading the config failed: $(cat "$work/reload")"
t display-message -p '#{config_files}' >"$work/sources"

t kill-server
exec 3>&-
wait "$client" || true

if grep -q '^%config-error' "$work/control.out"; then
    grep '^%config-error' "$work/control.out" >&2
    fail "tmux reported errors while loading its config"
fi
[ ! -s "$work/control.err" ] || { cat "$work/control.err" >&2; fail "tmux wrote to stderr"; }
[ ! -s "$work/reload" ] || { cat "$work/reload" >&2; fail "reloading the config printed output"; }

for file in options server-options window-options keys tools; do
    if grep -Eiq 'returned [1-9]|command not found|no such file|unknown command|unknown option' "$work/$file"; then
        fail "an error line in $file"
    fi
done

! grep -Eq 'Read-only file system|Permission denied' "$work/plugin-output" || {
    grep -E 'Read-only file system|Permission denied' "$work/plugin-output" >&2
    fail "a plugin writes into its own store directory"
}

expect() {
    grep -Eq -- "$2" "$work/$1" || fail "$1: no line matches $2"
}

grep -qx "$wrapper_conf" "$work/sources" || fail "the server did not load the wrapper config"

expect options '^prefix C-Space$'
expect options '^base-index 0$'
expect options '^status-keys emacs$'
expect options '^@resurrect-dir "\\?\$HOME/\.local/share/tmux/resurrect"$'
expect options '^status-right .*tokyo-night.*datetime-widget\.sh'
expect options '^status-left .*#S'
expect keys 'bind-key +-T prefix +C-s +run-shell .*/resurrect/scripts/save\.sh'
expect keys 'bind-key +-T prefix +C-r +run-shell .*/resurrect/scripts/restore\.sh'
expect keys 'bind-key +-T prefix +a +switch-client -T popup_pi'
expect keys 'bind-key +-T popup_pi +1 +run-shell .*/tmux-popups/scripts/toggle\.sh'
expect keys 'bind-key +-T prefix +R +source-file -F'
expect keys 'bind-key +-T prefix +\\\\ +run-shell .*/tmux-menus/items/main\.sh'
expect keys 'bind-key +-T prefix +Space +run-shell -b .*/tmux-thumbs/tmux-thumbs\.sh'
expect keys 'bind-key +-T prefix +Tab +run-shell .*/sidebar/scripts/toggle\.sh'
expect keys 'bind-key +-T prefix +m +run-shell -b .*/tmux-notify/scripts/notify\.sh'
expect keys 'bind-key +-T prefix +F +run-shell -b .*/tmux-fzf/main\.sh'
expect keys 'bind-key +-T prefix +/ +command-prompt .*/tmux-search/scripts/search\.sh'
expect keys 'bind-key +-T prefix +C-p +previous-window'
expect server-options '^focus-events on$'
expect server-options '^command-alias\[[0-9]+\] "thumbs-pick='
expect options '^status-right "#\(/nix/store/[^)]*/continuum/scripts/continuum_save\.sh\)#\(/nix/store/[^)]*/tokyo-night-tmux/src/battery-widget\.sh\)'
expect keys 'bind-key +-T prefix +W +run-shell -b "/nix/store/[^ ]*/tmux-fzf/scripts/window\.sh switch"'
expect keys 'bind-key +-T prefix +& +confirm-before'
expect keys 'bind-key +-T prefix +x +confirm-before'
expect tools '/bin/tmux$'
expect tools '/bin/sesh$'
expect tools '/bin/fzf$'
expect tools '/bin/git$'

grep -q 'tpm' "$wrapper_conf" && fail "the config still mentions tpm"
grep -Eq '\.config/tmux' "$wrapper_conf" && fail "the config still points into ~/.config/tmux"
last_plugin=$(grep -E '^run-shell /nix/store/' "$wrapper_conf" | tail -n 1)
case $last_plugin in
*/continuum/continuum.tmux) ;;
*) fail "continuum is not the last plugin: $last_plugin" ;;
esac
[ "$(grep -Ec '^run-shell /nix/store/' "$wrapper_conf")" -eq 12 ] || fail "expected twelve plugins"

echo ok
