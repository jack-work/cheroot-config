#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: direnv-wrapper.sh <wrapper>}
config=$wrapper/direnv-dot-dir

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home
mkdir -p "$HOME/.config/direnv/lib" "$work/project" "$work/flake-project"
unset DIRENV_CONFIG XDG_CONFIG_HOME XDG_DATA_HOME DIRENV_DIR DIRENV_FILE DIRENV_DIFF DIRENV_WATCHES

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v direnv)" = "$wrapper/bin/direnv" ] || fail "direnv on PATH is not the wrapper"
[ -f "$config/lib/nix-direnv.sh" ] || fail "the wrapper carries no nix-direnv"
[ ! -w "$config/lib/nix-direnv.sh" ] || fail "the baked nix-direnv is writable"

printf 'stray_marker() { :; }\nexport STRAY=read\n' >"$HOME/.config/direnv/direnvrc"
printf 'stray_lib() { :; }\n' >"$HOME/.config/direnv/lib/stray.sh"

cat >"$work/project/.envrc" <<'ENVRC'
nix_direnv_version 3.0.0
declare -F use_nix >/dev/null || { echo "use_nix is not defined" >&2; exit 1; }
declare -F use_flake >/dev/null || { echo "use_flake is not defined" >&2; exit 1; }
declare -F stray_marker >/dev/null && { echo "the stray direnvrc was read" >&2; exit 1; }
declare -F stray_lib >/dev/null && { echo "the stray lib was read" >&2; exit 1; }
export SYNTHETIC_ENVRC=loaded
ENVRC

direnv allow "$work/project" 2>"$work/err" || { cat "$work/err" >&2; fail "direnv allow failed"; }
[ -d "$HOME/.local/share/direnv/allow" ] || fail "the allow database is not under ~/.local/share/direnv"

(cd "$work/project" && direnv export json) >"$work/export" 2>"$work/err" || { cat "$work/err" >&2; fail "direnv export failed"; }
if grep -qv '^direnv: ' "$work/err"; then
    cat "$work/err" >&2
    fail "direnv reported an error"
fi
grep -q '"SYNTHETIC_ENVRC": *"loaded"' "$work/export" || { cat "$work/export" "$work/err" >&2; fail "the synthetic .envrc did not load"; }
grep -q STRAY "$work/export" && fail "the stray direnvrc leaked into the environment"

hooked=$(
    bash --norc --noprofile -c '
        export DIRENV_CONFIG='"$config"'
        eval "$(direnv hook bash)"
        cd '"$work/project"'
        _direnv_hook
        printf "%s" "$SYNTHETIC_ENVRC"
    ' 2>"$work/err"
)
[ "$hooked" = loaded ] || { cat "$work/err" >&2; fail "the bash hook did not load the .envrc on cd"; }

printf '{ outputs = { self }: { }; }\n' >"$work/flake-project/flake.nix"
printf 'use flake\nexport SYNTHETIC_FLAKE=reached\n' >"$work/flake-project/.envrc"
direnv allow "$work/flake-project"
(cd "$work/flake-project" && direnv export json) >"$work/export-flake" 2>"$work/err-flake" || true
grep -q 'use_flake is not defined\|command not found' "$work/err-flake" && { cat "$work/err-flake" >&2; fail "use_flake is not available to a .envrc"; }
[ -x "$work/flake-project/.direnv/bin/nix-direnv-reload" ] || { cat "$work/err-flake" >&2; fail "use_flake did not get past its preflight"; }

echo ok
