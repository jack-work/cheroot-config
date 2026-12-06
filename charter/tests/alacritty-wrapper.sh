#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: alacritty-wrapper.sh <wrapper> <source alacritty.toml> <theme file>}
source_toml=${2:?usage: alacritty-wrapper.sh <wrapper> <source alacritty.toml> <theme file>}
theme=${3:?usage: alacritty-wrapper.sh <wrapper> <source alacritty.toml> <theme file>}
baked=$wrapper/alacritty-config.toml

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home
mkdir -p "$HOME/.config/alacritty"
unset XDG_CONFIG_HOME WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v alacritty)" = "$wrapper/bin/alacritty" ] || fail "alacritty on PATH is not the wrapper"
grep -Fq -- "--config-file $baked" "$wrapper/bin/alacritty" || fail "the launcher does not pass the baked config"
[ -f "$baked" ] || fail "the wrapper carries no config"
[ ! -w "$baked" ] || fail "the baked config is writable"
[ -f "$theme" ] || fail "the theme the config imports is missing: $theme"

printf '[window]\nopacity = 0.1\n' >"$HOME/.config/alacritty/alacritty.toml"

python3 - "$baked" "$source_toml" "$theme" <<'PY' || fail "the baked config differs from config/alacritty/alacritty.toml"
import sys
import tomllib

baked, source, theme = sys.argv[1:4]


def fill(value):
    if isinstance(value, str):
        return value.replace("@KANAGAWA@", theme)
    if isinstance(value, list):
        return [fill(item) for item in value]
    if isinstance(value, dict):
        return {key: fill(item) for key, item in value.items()}
    return value


with open(baked, "rb") as handle:
    got = tomllib.load(handle)
with open(source, "rb") as handle:
    want = fill(tomllib.load(handle))

for key in sorted(set(got) | set(want)):
    if got.get(key) != want.get(key):
        print("section differs:", key, file=sys.stderr)
sys.exit(0 if got == want else 1)
PY

validate() {
    local file=$1
    alacritty migrate --dry-run --config-file "$file" >"$work/migrated" 2>"$work/err" || { cat "$work/err" >&2; return 1; }
    grep -q 'Skipping migration for nonexistent path' "$work/migrated" && return 1
    grep -q 'Successfully migrated' "$work/migrated" || return 1
    python3 - "$file" "$work/migrated" <<'PY'
import re
import sys
import tomllib

file = sys.argv[1]
with open(sys.argv[2]) as handle:
    text = handle.read()
block = re.search(
    r'v-----Start TOML for "' + re.escape(file) + r'"-----v\n(.*?)\n\^-----End TOML for "' + re.escape(file) + r'"-----\^',
    text,
    re.S,
)
if block is None:
    sys.exit(1)
with open(file, "rb") as handle:
    original = tomllib.load(handle)
sys.exit(0 if tomllib.loads(block.group(1)) == original else 1)
PY
}

validate "$baked" || fail "alacritty migrate rejects the baked config, or finds a pending rename or a missing import"

printf '[window\nopacity = 0.5\n' >"$work/syntax.toml"
validate "$work/syntax.toml" 2>/dev/null && fail "canary: a TOML syntax error passes the validator"

printf 'live_config_reload = true\n' >"$work/renamed.toml"
validate "$work/renamed.toml" 2>/dev/null && fail "canary: a key that migrate would move passes the validator"

printf 'general.import = ["%s/missing-theme.toml"]\n' "$work" >"$work/import.toml"
validate "$work/import.toml" 2>/dev/null && fail "canary: an import of a missing file passes the validator"

echo ok
