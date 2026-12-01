command -v fzf >/dev/null 2>&1 || return 0

__fzf_widget_defaults=(--cycle --layout=reverse --border --height=90% --preview-window=wrap --marker='*')
__fzf_preview_path='if [ -d {} ]; then ls -A -F {}; elif [ -f {} ]; then bat --style=numbers --color=always -- {}; else file -- {}; fi'
__fzf_preview_status='l={}; p=${l:3}; case ${l:0:2} in "??") bat --style=numbers --color=always -- "$p" ;; *) git diff --color=always HEAD -- "${p##*-> }" ;; esac'

__fzf_widget() {
    if [[ -v FZF_DEFAULT_OPTS || -v FZF_DEFAULT_OPTS_FILE ]]; then
        SHELL=$BASH fzf "$@"
    else
        SHELL=$BASH fzf "${__fzf_widget_defaults[@]}" "$@"
    fi
}

__fzf_token() {
    local left=${READLINE_LINE:0:READLINE_POINT}
    REPLY=${left##*[[:space:]]}
}

__fzf_replace_token() {
    local left=${READLINE_LINE:0:READLINE_POINT} right=${READLINE_LINE:READLINE_POINT}
    left=${left%"${left##*[[:space:]]}"}$1
    READLINE_LINE=$left$right
    READLINE_POINT=${#left}
}

__fzf_search_directory() {
    local fd=fd tok dir sel line q prefix='' out=()
    command -v fdfind >/dev/null 2>&1 && fd=fdfind
    __fzf_token
    tok=$REPLY
    dir=${tok/#\~/$HOME}
    if [[ $tok == */ && -d $dir ]]; then
        prefix=$dir
        sel=$("$fd" --color=always --base-directory="$dir" 2>/dev/null |
            __fzf_widget --multi --ansi --prompt="Directory $tok> " --preview="cd ${dir@Q} && $__fzf_preview_path")
    else
        sel=$("$fd" --color=always 2>/dev/null |
            __fzf_widget --multi --ansi --prompt='Directory> ' --query="$tok" --preview="$__fzf_preview_path")
    fi
    [[ -n $sel ]] || return 0
    while IFS= read -r line; do
        printf -v q %q "$prefix$line"
        out+=("$q")
    done <<<"$sel"
    __fzf_replace_token "${out[*]}"
}

__fzf_search_git_log() {
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
        echo '__fzf_search_git_log: not in a git repository' >&2
        return 0
    fi
    local sel line short=() full=()
    __fzf_token
    sel=$(git log --no-show-signature --color=always --date=short \
        --format=format:'%C(bold blue)%h%C(reset) - %C(cyan)%ad%C(reset) %C(yellow)%d%C(reset) %C(normal)%s%C(reset)  %C(dim normal)[%an]%C(reset)' |
        __fzf_widget --ansi --multi --scheme=history --prompt='Git Log> ' \
            --preview='git show --color=always --stat --patch {1}' --query="$REPLY")
    [[ -n $sel ]] || return 0
    while IFS= read -r line; do short+=("${line%% *}"); done <<<"$sel"
    mapfile -t full < <(git rev-parse "${short[@]}")
    __fzf_replace_token "${full[*]}"
}

__fzf_search_git_status() {
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
        echo '__fzf_search_git_status: not in a git repository' >&2
        return 0
    fi
    local sel line paths=()
    __fzf_token
    sel=$(git -c color.status=always status --short |
        __fzf_widget --ansi --multi --prompt='Git Status> ' --query="$REPLY" --nth='2..' \
            --preview="$__fzf_preview_status")
    [[ -n $sel ]] || return 0
    while IFS= read -r line; do
        if [[ $line == R* ]]; then
            paths+=("${line##*-> }")
        else
            paths+=("${line:3}")
        fi
    done <<<"$sel"
    __fzf_replace_token "${paths[*]}"
}

__fzf_search_processes() {
    local sel line pid pids=()
    __fzf_token
    sel=$(ps -A -opid,command |
        __fzf_widget --multi --ansi --header-lines=1 --prompt='Processes> ' --query="$REPLY" \
            --preview="ps -o 'pid,ppid=PARENT,user,%cpu,rss=RSS_IN_KB,start=START_TIME,command' -p {1} || echo 'Cannot preview {1} because it exited.'" \
            --preview-window='bottom:4:wrap')
    [[ -n $sel ]] || return 0
    while read -r pid line; do pids+=("$pid"); done <<<"$sel"
    __fzf_replace_token "${pids[*]}"
}

__fzf_search_variables() {
    local __fzf_vars __fzf_v __fzf_sel __fzf_tok __fzf_names=()
    __fzf_vars=$(mktemp -d) || return 0
    for __fzf_v in $(compgen -v); do
        [[ $__fzf_v == __fzf_* ]] || declare -p "$__fzf_v" >"$__fzf_vars/$__fzf_v" 2>/dev/null
    done
    __fzf_token
    __fzf_tok=$REPLY
    __fzf_sel=$(compgen -v | grep -v '^__fzf_' |
        __fzf_widget --multi --prompt='Variables> ' --preview-window=wrap \
            --preview="cat ${__fzf_vars@Q}/{}" --query="${__fzf_tok#\$}")
    rm -rf -- "$__fzf_vars"
    [[ -n $__fzf_sel ]] || return 0
    mapfile -t __fzf_names <<<"$__fzf_sel"
    [[ $__fzf_tok == \$* ]] && __fzf_names=("${__fzf_names[@]/#/\$}")
    __fzf_replace_token "${__fzf_names[*]}"
}

bind -x '"\e\C-f": __fzf_search_directory'
bind -x '"\e\C-l": __fzf_search_git_log'
bind -x '"\e\C-s": __fzf_search_git_status'
bind -x '"\e\C-p": __fzf_search_processes'
bind -x '"\C-v": __fzf_search_variables'
