#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: mako-wrapper.sh <wrapper> <source mako config>}
source_config=${2:?usage: mako-wrapper.sh <wrapper> <source mako config>}
baked=$wrapper/mako-config.ini

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home XDG_RUNTIME_DIR=$work/run
mkdir -p "$HOME/.config/mako" "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
unset XDG_CONFIG_HOME WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY DBUS_SESSION_BUS_ADDRESS

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v mako)" = "$wrapper/bin/mako" ] || fail "mako on PATH is not the wrapper"
[ "$(command -v makoctl)" = "$wrapper/bin/makoctl" ] || fail "makoctl on PATH is not the wrapper's"
grep -Fq -- "--config=$baked" "$wrapper/bin/mako" || fail "the launcher does not pass the baked config"
[ ! -w "$baked" ] || fail "the baked config is writable"
cmp -s "$baked" "$source_config" || fail "the baked config differs from config/mako/config"

for unit in share/dbus-1/services/fr.emersion.mako.service share/systemd/user/mako.service; do
    grep -Fq "=$wrapper/bin/mako" "$wrapper/$unit" || fail "$unit does not start the wrapper"
done

accepts() {
    local config=$1
    timeout 20 "$wrapper/bin/mako" --config="$config" >/dev/null 2>"$work/err" </dev/null || true
    grep -q 'Failed to parse' "$work/err" && return 1
    grep -q 'Failed to connect to user bus' "$work/err"
}

accepts "$baked" || fail "mako rejects the baked config"

printf 'this is not a mako option\n' >"$HOME/.config/mako/config"
timeout 20 mako >/dev/null 2>"$work/err" </dev/null || true
grep -q 'Failed to parse' "$work/err" && fail "the stray ~/.config/mako/config was read"
grep -q 'Failed to connect to user bus' "$work/err" || fail "the wrapper did not get past its config: $(cat "$work/err")"

printf 'border-radius=abc\n' >"$work/bad-value.conf"
accepts "$work/bad-value.conf" && fail "canary: a value of the wrong type passes the validator"

printf 'no-such-option=1\n' >"$work/unknown.conf"
accepts "$work/unknown.conf" && fail "canary: an unknown option passes the validator"

printf '[app-name=synthetic\ndefault-timeout=0\n' >"$work/section.conf"
accepts "$work/section.conf" && fail "canary: an unterminated section passes the validator"

echo ok
