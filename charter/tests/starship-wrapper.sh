#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: starship-wrapper.sh <wrapper> <source starship.toml>}
source_toml=${2:?usage: starship-wrapper.sh <wrapper> <source starship.toml>}

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home TERM=xterm-256color STARSHIP_SHELL=bash
mkdir -p "$HOME/.config" "$work/project/sub"
unset STARSHIP_CONFIG XDG_CONFIG_HOME FIGARO_PROMPT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v starship)" = "$wrapper/bin/starship" ] || fail "starship on PATH is not the wrapper"

printf 'format = "STRAY"\n' >"$HOME/.config/starship.toml"

git -C "$work/project" init -q -b synthetic-branch
printf 'one\n' >"$work/project/sub/file.txt"
git -C "$work/project" add .
git -C "$work/project" -c user.name=synthetic -c user.email=synthetic@example.invalid commit -qm synthetic

prompt() { (cd "$work/project/sub" && starship prompt --terminal-width 80 "$@") 2>"$work/err" | sed -e 's/\\\[//g' -e 's/\\\]//g'; }

prompt >"$work/prompt"
[ ! -s "$work/err" ] || { cat "$work/err" >&2; fail "starship wrote to stderr: a config error"; }
grep -q STRAY "$work/prompt" && fail "the stray ~/.config/starship.toml was read"
grep -q 'project/sub' "$work/prompt" || fail "no directory in the prompt"
grep -q 'synthetic-branch' "$work/prompt" || fail "no git branch in the prompt"
grep -q $'\e\\[1;38;2;126;156;216m' "$work/prompt" || fail "the directory is not crystal_blue from the kanagawa palette"
grep -q $'\e\\[1;38;2;152;187;108m❯' "$work/prompt" || fail "the character is not spring_green"
grep -q 'synthetic-aria' "$work/prompt" && fail "the figaro segment shows without FIGARO_PROMPT"

FIGARO_PROMPT=synthetic-aria prompt >"$work/prompt-aria"
grep -q 'synthetic-aria' "$work/prompt-aria" || fail "the figaro segment is missing"

prompt --status 1 >"$work/prompt-failed"
grep -q $'\e\\[1;38;2;255;93;98m❯' "$work/prompt-failed" || fail "a failed status is not peach_red"

starship print-config palette | grep -qx 'palette = "kanagawa"' || fail "the palette is not baked"

starship init bash --print-full-init >"$work/init"
grep -q "$wrapper/bin/starship prompt" "$work/init" || fail "the bash init does not call the wrapper"
grep -Eq '/nix/store/[^ ]*starship[^ ]*/bin/starship' "$work/init" || fail "the bash init has no store path"
[ "$(grep -Eo '/nix/store/[^ )]*/bin/starship' "$work/init" | sort -u)" = "$wrapper/bin/starship" ] || fail "the bash init calls a starship other than the wrapper"

hooked=$(
    cd "$work/project/sub"
    bash --norc --noprofile -c '
        eval "$(starship init bash --print-full-init)"
        starship_precmd
        printf "%s" "$PS1"
    ' 2>"$work/err"
)
[ ! -s "$work/err" ] || { cat "$work/err" >&2; fail "the hook wrote to stderr"; }
grep -q '38;2;126;156;216' <<<"$hooked" || fail "the hooked prompt has no palette: the hook lost the wrapper's config"

baked=$(readlink -f "$wrapper/starship.toml")
[ "$(tomlq -S . "$baked")" = "$(tomlq -S . "$source_toml")" ] || fail "the baked starship.toml differs from config/starship/starship.toml"

echo ok
