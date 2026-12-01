#!/usr/bin/env bash
set -euo pipefail

prompt=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/run/figaro"
cat >"$work/bin/figaro" <<FAKE
#!$BASH
echo called >>"$work/calls"
printf '{"id":"x","handle":"ppid-%s","state":"idle","context_tokens":250,"context_limit":1000}\n' "\$PPID"
FAKE
chmod +x "$work/bin/figaro"

run() {
    rm -f "$work/calls"
    env -u FIGARO_ARIA PATH="$work/bin:$PATH" XDG_RUNTIME_DIR="$work/run" "$@" bash --norc --noprofile -c "$(cat)"
}

calls() { [[ -f $work/calls ]] && wc -l <"$work/calls" || echo 0; }

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

out=$(run <<SH
. '$prompt'
printf '{"version":2,"bindings":[{"pid":%s,"figaro_id":"x"}]}' \$\$ >"\$XDG_RUNTIME_DIR/figaro/bindings.json"
__figaro_prompt_refresh
echo "\$\$|\${FIGARO_PROMPT-}"
SH
)
[[ $out == "${out%%|*}|ppid-${out%%|*} ◐ 25%" ]] ||
    fail "a bound shell must ask figaro itself, as figaro's parent, or the binding is lost: got '$out'"

out=$(run <<SH
. '$prompt'
printf '{"version":2,"bindings":[{"pid":1,"figaro_id":"x"}]}' >"\$XDG_RUNTIME_DIR/figaro/bindings.json"
FIGARO_PROMPT=stale
export FIGARO_PROMPT
__figaro_prompt_refresh
echo "\${FIGARO_PROMPT-unset}"
SH
)
[[ $out == unset && $(calls) == 0 ]] ||
    fail "an unbound shell must not run figaro and must clear the segment: got '$out', $(calls) calls"

out=$(run <<SH
rm -rf "\$XDG_RUNTIME_DIR/figaro"
. '$prompt'
__figaro_prompt_refresh
echo "\${FIGARO_PROMPT-unset}"
SH
)
mkdir -p "$work/run/figaro"
[[ $out == unset && $(calls) == 0 ]] ||
    fail "with the daemon down the hook must cost no process: got '$out', $(calls) calls"

out=$(run FIGARO_ARIA=x <<SH
. '$prompt'
rm -f "\$XDG_RUNTIME_DIR/figaro/bindings.json"
__figaro_prompt_refresh
echo "\${FIGARO_PROMPT-unset}"
SH
)
[[ $out == ppid-* && $(calls) == 1 ]] ||
    fail "a shell carrying FIGARO_ARIA must ask figaro: got '$out', $(calls) calls"

out=$(run <<SH
. '$prompt'
(exit 7)
__figaro_prompt_refresh
echo \$?
SH
)
[[ $out == 7 ]] || fail "the hook must hand the last command's status on to the prompt: got '$out'"

echo "figaro prompt hook: ok"
