#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: rofi-wrapper.sh <wrapper> <config dir with config.rasi and kanagawa.rasi> <plain rofi package>}
source_dir=${2:?usage: rofi-wrapper.sh <wrapper> <config dir with config.rasi and kanagawa.rasi> <plain rofi package>}
plain=${3:?usage: rofi-wrapper.sh <wrapper> <config dir with config.rasi and kanagawa.rasi> <plain rofi package>}
plain=$plain/bin/rofi
baked=$wrapper/rofi-config.rasi

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home XDG_RUNTIME_DIR=$work/run XDG_CACHE_HOME=$work/cache
mkdir -p "$HOME/.config/rofi" "$XDG_RUNTIME_DIR" "$XDG_CACHE_HOME"
chmod 700 "$XDG_RUNTIME_DIR"
unset XDG_CONFIG_HOME XDG_DATA_HOME WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v rofi)" = "$wrapper/bin/rofi" ] || fail "rofi on PATH is not the wrapper"
grep -Fq -- "-config $baked" "$wrapper/bin/rofi" || fail "the launcher does not pass the baked config"
[ ! -w "$baked" ] || fail "the baked config is writable"

reference() {
    local home=$work/reference-home
    rm -rf "$home"
    mkdir -p "$home/.config/rofi"
    cp "$source_dir/config.rasi" "$source_dir/kanagawa.rasi" "$home/.config/rofi/"
    HOME=$home XDG_CONFIG_HOME=$home/.config "$plain" "$@"
}

reference -dump-config >"$work/reference-config"
reference -dump-theme >"$work/reference-theme"
"$plain" -no-config -dump-theme >"$work/default-theme"
cmp -s "$work/reference-theme" "$work/default-theme" && fail "the reference theme is the default theme: the source theme is not read"

printf 'configuration { timeout { delay: 77; } }\n@theme "stray"\n' >"$HOME/.config/rofi/config.rasi"
printf '* { bg-color: #ff00ff; }\n' >"$HOME/.config/rofi/stray.rasi"

same_as_reference() {
    local config=$1
    timeout 20 "$plain" -config "$config" -dump-config >"$work/got-config" 2>/dev/null || return 1
    timeout 20 "$plain" -config "$config" -dump-theme >"$work/got-theme" 2>/dev/null || return 1
    cmp -s "$work/got-config" "$work/reference-config" && cmp -s "$work/got-theme" "$work/reference-theme"
}

rofi -dump-config >"$work/baked-config"
rofi -dump-theme >"$work/baked-theme"
cmp -s "$work/baked-config" "$work/reference-config" || fail "the wrapper's configuration differs from the repo's config.rasi"
cmp -s "$work/baked-theme" "$work/reference-theme" || fail "the wrapper's theme differs from the repo's kanagawa.rasi"
grep -q 'delay: *77' "$work/baked-config" && fail "the stray ~/.config/rofi/config.rasi was read"

rofi -help 2>/dev/null | sed -n '/^Parsed files/,$p' >"$work/parsed"
grep -Fq "$baked" "$work/parsed" || fail "rofi did not parse the baked config"
grep -Eq '/nix/store/[^/]+-kanagawa\.rasi$' "$work/parsed" || fail "rofi did not parse a theme from the store"
grep -Fq "$HOME" "$work/parsed" && fail "rofi parsed a file under the home directory"

same_as_reference "$baked" || fail "the validator rejects the baked config"

sed 's/#1f1f28/#ff00ff/' "$source_dir/kanagawa.rasi" >"$work/mutated-theme.rasi"
cmp -s "$source_dir/kanagawa.rasi" "$work/mutated-theme.rasi" && fail "canary setup: the source theme has no #1f1f28 to mutate"
printf '@theme "%s"\n' "$work/mutated-theme.rasi" >"$work/mutated.rasi"
same_as_reference "$work/mutated.rasi" && fail "canary: a changed colour in the theme passes the validator"

printf '@theme "%s/no-such-theme.rasi"\n' "$work" >"$work/dangling.rasi"
same_as_reference "$work/dangling.rasi" && fail "canary: a theme that does not exist passes the validator"

printf 'configuration {\n  timeout {\n' >"$work/syntax.rasi"
same_as_reference "$work/syntax.rasi" && fail "canary: a syntax error passes the validator"

echo ok
