#!/usr/bin/env bash
set -euo pipefail

wrapper=${1:?usage: git-wrapper.sh <wrapper>}
managed=$wrapper/gitconfig

work=${TEST_WORK:-$(mktemp -d)}
export HOME=$work/home GH_CONFIG_DIR=$work/gh TERM=xterm-256color
mkdir -p "$HOME" "$GH_CONFIG_DIR"
unset XDG_CONFIG_HOME GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_NOSYSTEM GIT_PAGER PAGER

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

[ "$(command -v git)" = "$wrapper/bin/git" ] || fail "git on PATH is not the wrapper"
[ ! -w "$managed" ] || fail "the managed config is writable"

git config --list --show-scope --show-origin >"$work/list"
grep -Fq "system	file:$managed	user.name=Synthetic Name" "$work/list" || fail "user.name is not read from the managed config"
grep -Fq "system	file:$managed	user.email=synthetic@example.invalid" "$work/list" || fail "user.email is not read from the managed config"
grep -v "	file:$managed	" "$work/list" | grep -q '	file:' && fail "a config file other than the managed one is read in a fresh HOME"

delta=$(git config interactive.diffFilter)
delta=${delta% --color-only}
[ -x "$delta" ] || fail "interactive.diffFilter does not name a delta executable: $delta"
for command in blame diff log show; do
    [ "$(git config "pager.$command")" = "$delta" ] || fail "pager.$command is not delta"
done
[ "$(git config --get-all credential.https://github.com.helper | paste -sd'|')" = '|!gh auth git-credential' ] || fail "the github credential helper is not gh"
[ "$(git config --get-all credential.https://gist.github.com.helper | paste -sd'|')" = '|!gh auth git-credential' ] || fail "the gist credential helper is not gh"

repo=$work/repo
git init -q "$repo"
[ "$(git -C "$repo" symbolic-ref --short HEAD)" = synthetic-trunk ] || fail "init.defaultBranch is not read"
printf 'alpha\nbeta\n' >"$repo/file.txt"
git -C "$repo" add file.txt
git -C "$repo" commit -qm one
[ "$(git -C "$repo" log -1 --format='%an <%ae>')" = 'Synthetic Name <synthetic@example.invalid>' ] || fail "the commit does not carry the managed identity"
printf 'alpha\ngamma\n' >"$repo/file.txt"

git -C "$repo" diff >"$work/plain"
grep -q '^diff --git' "$work/plain" || fail "plain git diff has no diff header"
script -qec "git -C $repo diff" /dev/null | tr -d '\r' >"$work/paged"
grep -q '^diff --git' "$work/paged" && fail "the paged diff did not go through delta"
grep -q 'gamma' "$work/paged" || fail "the paged diff lost its content"
grep -q 'file.txt' "$work/paged" || fail "the paged diff does not name the file"
grep -q $'\e\\[' "$work/paged" || fail "the paged diff is not coloured by delta"

if git config --system synthetic.key value 2>"$work/system-write"; then
    fail "git config --system wrote to the store"
fi
[ ! -e "$HOME/.gitconfig" ] || fail "a failed system write left a file in HOME"

git config --global alias.synthetic 'status -sb'
[ "$(git config --show-scope --show-origin --get alias.synthetic)" = "global	file:$HOME/.gitconfig	status -sb" ] || fail "git config --global did not land in ~/.gitconfig"
[ "$(git config alias.synthetic)" = 'status -sb' ] || fail "a global write is not read back"

git config --global user.name 'Local Name'
[ "$(git config user.name)" = 'Local Name' ] || fail "the writable global layer does not override the managed config"
git config --global --unset user.name
[ "$(git config user.name)" = 'Synthetic Name' ] || fail "unsetting the global value does not restore the managed one"

gh auth setup-git --hostname github.com --force
grep -q 'auth git-credential' "$HOME/.gitconfig" || fail "gh auth setup-git did not write its credential helper into ~/.gitconfig"
[ "$(git config --show-scope --show-origin --get-all credential.https://github.com.helper | grep -c "	file:$HOME/.gitconfig	")" -ge 1 ] || fail "gh's helper is not read back from ~/.gitconfig"

git -C "$repo" config --local synthetic.local yes
[ "$(git -C "$repo" config synthetic.local)" = yes ] || fail "a repository config is not read"

echo ok
