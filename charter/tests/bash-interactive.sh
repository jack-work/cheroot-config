#!/usr/bin/env bash
set -uo pipefail

gen=$(readlink -f "${1:?usage: bash-interactive.sh <home-manager-generation> [aria-id]}")
aria=${2-}
work=$(mktemp -d /tmp/bash-interactive.XXXXXX)
sock=bash-interactive-$$
T() { tmux -L "$sock" "$@"; }
cleanup() {
    T kill-server 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT

home=$work/home
mkdir -p "$home" "$work/fake"
cp -rs "$gen/home-files/." "$home/"
find "$home" -type d -exec chmod u+w {} +
mkdir -p "$home/.local/share" "$home/.cache"
ln -s "$gen/home-path" "$home/.nix-profile"

cat >"$work/fake/niri" <<'EOF'
#!/usr/bin/env bash
echo '{"id":1,"app_id":"Alacritty","pid":1,"is_focused":true}'
EOF
cat >"$work/fake/notify-send" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$work/notified"
EOF
chmod +x "$work/fake/niri" "$work/fake/notify-send"

repo=$work/repo
mkdir -p "$repo/cyc"
git -C "$repo" init -q -b main
printf 'module x\n' >"$repo/go.mod"
printf 'readme\n' >"$repo/README.md"
printf 'one\n' >"$repo/tracked.txt"
git -C "$repo" add . && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
printf 'two\n' >>"$repo/tracked.txt"
touch "$repo/cyc/a1" "$repo/cyc/a2"

base_path=$work/fake:$gen/home-path/bin:/usr/local/bin:/usr/bin:/bin:$HOME/.nix-profile/bin
start() {
    T new-session -d -x 200 -y 50 -s "$1" -c "$repo" \
        "env -u SSH_CONNECTION -u FIGARO_NO_BIND -u FIGARO_ARIA -u WAYLAND_DISPLAY ${3-} HOME=$home STARSHIP_CONFIG=$home/.config/starship.toml PATH=$base_path NIRI_SOCKET=$work/niri.sock TERM=tmux-256color ${2:-/usr/bin/bash -i}"
}

pass=0
failed=0
ok() {
    echo "ok    $1"
    pass=$((pass + 1))
}
no() {
    echo "FAIL  $1"
    [[ -n ${VERBOSE-} ]] && T capture-pane -p -t "${S:-t}" | grep -v '^$' | tail -12 | sed 's/^/      | /'
    failed=$((failed + 1))
}
check() {
    local name=$1
    shift
    if "$@"; then ok "$name"; else no "$name"; fi
}
has() { grep -qE -- "$1" <<<"$2"; }
lacks() { ! grep -qE -- "$1" <<<"$2"; }
screen_lacks() { ! screen | grep -qE -- "$1"; }

screen() { T capture-pane -p -t "${S:-t}" -S -200; }
line() { T capture-pane -p -t "${S:-t}" | grep -v '^$' | tail -1; }
wait_for() {
    local i
    for ((i = 0; i < ${2:-60}; i++)); do
        screen | grep -qE -- "$1" && return 0
        sleep 0.1
    done
    return 1
}
wait_line() {
    local i
    for ((i = 0; i < ${2:-60}; i++)); do
        line | grep -qE -- "$1" && return 0
        sleep 0.1
    done
    return 1
}
n=0
run() {
    n=$((n + 1))
    T send-keys -t "${S:-t}" C-e C-u
    T send-keys -t "${S:-t}" -l -- "echo BEGIN-$n; $1; echo DONE-$n"
    T send-keys -t "${S:-t}" Enter
    wait_for "^DONE-$n" "${2:-80}" && wait_line '^❯$'
}
enter() {
    T send-keys -t "${S:-t}" C-e C-u
    T send-keys -t "${S:-t}" -l -- "$1"
    T send-keys -t "${S:-t}" Enter
    sleep 0.2
    wait_line '^❯$' "${2:-80}"
}
out() { screen | sed -n "/^BEGIN-$n\$/,/^DONE-$n\$/p" | sed '1d;$d'; }
keys() { T send-keys -t "${S:-t}" "$@"; }
type_() { T send-keys -t "${S:-t}" -l -- "$1"; }
reset_line() {
    T send-keys -t "${S:-t}" C-e C-u
    wait_line '^❯$'
}

T start-server
T set -g set-clipboard on
start t
check "first prompt draws" wait_for '❯'
check "no language module in a go repo" screen_lacks 'via'
check "git branch in the prompt" wait_for 'main'


aliases=(ls la ll lt l. .. ... .... ..... ...... grep egrep fgrep dir vdir psmem psmem10 jctl tarnow untar wget tb fig q qe qf l x dotfiles)
command -v pacman >/dev/null && aliases+=(fixpacman grubup cleanup apt apt-get gitpkg update)
command -v cachyos-rate-mirrors >/dev/null && aliases+=(mirror)
command -v expac >/dev/null && aliases+=(big rip)
command -v hwinfo >/dev/null && aliases+=(hw)
run "for a in ${aliases[*]}; do [[ \$(type -t -- \"\$a\") == alias ]] || echo MISSING-\$a; done"
check "aliases (${#aliases[@]})" lacks MISSING "$(out)"

fns=(backup copy clipcopy path_prepend)
[ -d /opt/miniconda3 ] && fns+=(conda)
run "for f in ${fns[*]}; do [[ \$(type -t \$f) == function ]] || echo MISSING-\$f; done"
check "functions (${fns[*]})" lacks MISSING "$(out)"

run "echo x > b.txt && backup b.txt && cat b.txt.bak"
check "backup" has '^x$' "$(out)"

run "clipcopy hello clip"
check "clipcopy args (OSC 52)" bash -c "[[ \$(tmux -L $sock show-buffer) == 'hello clip' ]]"
run "echo piped | clipcopy"
check "clipcopy stdin (OSC 52)" bash -c "[[ \$(tmux -L $sock show-buffer) == piped ]]"

enter "echo alpha beta"
reset_line
type_ 'echo !$'
keys Space
check '!$ expands on space' wait_line 'echo beta$'
reset_line
type_ '!!'
keys Space
check '!! expands on space' wait_line 'echo alpha beta$'
reset_line

run "history 1"
check "history carries timestamps" has '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}' "$(out)"
check "history is appended at every prompt" grep -q 'echo alpha beta' "$home/.bash_history"

type_ 'echo foo bar'
keys C-w
check "ctrl-w kills a word" wait_line 'echo foo$'
reset_line
type_ 'echo al'
keys Up
check "up searches history by prefix" wait_line 'echo alpha beta$'
reset_line

type_ 'git rebas'
keys Tab
check "tab completes git subcommands (carapace)" wait_line 'git rebase'
reset_line
type_ 'ls cyc/a'
keys Tab
keys Tab
check "tab cycles candidates (menu-complete)" wait_line 'ls cyc/a1'
keys Tab
check "tab cycles to the next candidate" wait_line 'ls cyc/a2'
reset_line
run 'echo "git=$_fzf_orig_completion_git"'
check "carapace completes git under fzf's ** wrapper" has 'git=.*_carapace_completer' "$(out)"
type_ 'busctl --us'
keys Tab
check "bash-completion completes what carapace lacks" wait_line 'busctl --user'
reset_line

type_ 'echo '
keys C-r
check "ctrl-r opens fzf history" wait_for '[0-9]+/[0-9]+'
type_ 'alpha beta'
keys Enter
check "ctrl-r puts the command back" wait_line 'echo alpha beta$'
reset_line
type_ 'cat '
keys C-t
check "ctrl-t opens fzf files" wait_for '[0-9]+/[0-9]+'
type_ 'README'
keys Enter
check "ctrl-t inserts the path" wait_line 'cat README.md'
reset_line
keys M-c
check "alt-c opens fzf dirs" wait_for '[0-9]+/[0-9]+'
type_ 'cyc'
keys Enter
run "pwd"
check "alt-c changes directory" has '/cyc$' "$(out)"
run "cd $repo"

type_ 'cat '
keys M-C-f
check "ctrl-alt-f opens directory search" wait_for 'Directory>'
type_ 'tracked'
keys Enter
check "ctrl-alt-f inserts the path" wait_line 'cat tracked.txt'
reset_line
type_ 'git show '
keys M-C-l
check "ctrl-alt-l opens git log" wait_for 'Git Log>'
keys Enter
check "ctrl-alt-l inserts the full hash" wait_line 'git show [0-9a-f]{40}'
reset_line
type_ 'git add '
keys M-C-s
check "ctrl-alt-s opens git status" wait_for 'Git Status>'
type_ 'tracked'
keys Enter
check "ctrl-alt-s inserts the path" wait_line 'git add tracked.txt'
reset_line
type_ 'kill '
keys M-C-p
check "ctrl-alt-p opens processes" wait_for 'Processes>'
type_ 'tmux'
keys Enter
check "ctrl-alt-p inserts the pid" wait_line 'kill [0-9]+'
reset_line
type_ 'echo $HISTTIME'
keys C-v
check "ctrl-v opens variables" wait_for 'Variables>'
keys Enter
check "ctrl-v inserts the variable" wait_line 'echo \$HISTTIMEFORMAT'
reset_line
type_ 'cat **'
keys Tab
check "** tab opens fzf" wait_for '[0-9]+/[0-9]+'
keys Escape
reset_line

run "cd $repo/cyc"
run "cd /"
run "z cyc && pwd"
check "zoxide jumps" has '/cyc$' "$(out)"
run "cd $repo && mkdir -p de && echo 'export BN_DIRENV=yes' > de/.envrc && direnv allow de"
run "cd de"
run 'echo "direnv=$BN_DIRENV"'
check "direnv loads on cd" has 'direnv=yes' "$(out)"
run "cd $repo"

run "__done_min_seconds=1"
enter "sleep 2"
check "done notifies after a long command" grep -qE 'Done in [23]s' "$work/notified"
enter "sleep 2; false"
check "done reports a failure" grep -qE 'Failed \(1\) after [23]s' "$work/notified"
cat "$work/notified" | sed "s/^/      notified: /"
: >"$work/notified"
enter "git --version >/dev/null; sleep 2"
check "done skips git commands" test ! -s "$work/notified"

enter "false"
check "failed status turns the prompt red" bash -c "tmux -L $sock capture-pane -e -p -t t | grep '❯' | tail -1 | grep -q '38;2;255;93;98'"

run 'echo "wl=$WAYLAND_DISPLAY"'
if systemctl --user show-environment 2>/dev/null | grep -q '^WAYLAND_DISPLAY='; then
    check "lost WAYLAND_DISPLAY is restored" has 'wl=.+' "$(out)"
fi

run 'tr : "\n" <<<"$PATH" | sort | uniq -d | wc -l; bash -ic "echo \$PATH" 2>/dev/null | tail -1 > /tmp/bi-inner-$$; [[ $(cat /tmp/bi-inner-$$) == "$PATH" ]] && echo SAME; rm -f /tmp/bi-inner-$$'
check "PATH has no duplicates" has '^0$' "$(out)"
check "nested bash keeps PATH" has '^SAME$' "$(out)"
p=$(env -i HOME="$home" PATH=/usr/bin:/bin /usr/bin/bash -c '. ~/.bashrc; echo "$PATH"')
check "non-interactive bash gets the env phase (ssh commands)" has "$home/.nix-profile/bin" "$p"

S=login start login "/usr/bin/bash -l"
S=login check "login shell draws the prompt" wait_for '❯'
S=login run 'echo "fzf=$(type -t __fzf_search_git_log) hm=${__HM_SESS_VARS_SOURCED-}"'
S=login check "login shell reads profile and bashrc" has 'fzf=function hm=1' "$(S=login out)"

if [[ -n $aria ]]; then
    S=fig start fig "/usr/bin/bash -i" "FIGARO_ARIA=$aria"
    S=fig check "figaro segment shows the aria" wait_for '󱌃 [^ ]+ [●◐○❄]'
fi
S=unbound start unbound "/usr/bin/bash -i" "-u FIGARO_ARIA"
S=unbound wait_for '❯' >/dev/null
S=unbound check "unbound shell shows no figaro segment" screen_lacks '󱌃'

echo "passed $pass, failed $failed"
[[ $failed == 0 ]]
