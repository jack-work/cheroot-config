[[ -z ${SSH_CONNECTION-} && -n ${NIRI_SOCKET-} ]] || return 0
command -v notify-send >/dev/null 2>&1 && command -v niri >/dev/null 2>&1 || return 0

__done_min_seconds=10

__done_descends() {
    local p=$1 stat
    while ((p > 1)); do
        [[ $p == "$2" ]] && return 0
        read -r stat <"/proc/$p/stat" 2>/dev/null || return 1
        stat=${stat##*) }
        p=${stat#* }
        p=${p%% *}
    done
    return 1
}

__done_window_focused() {
    local json pid attached active client
    json=$(niri msg --json focused-window 2>/dev/null) || return 1
    [[ $json =~ \"pid\":([0-9]+) ]] || return 1
    pid=${BASH_REMATCH[1]}
    if [[ -z ${TMUX_PANE-} ]]; then
        __done_descends $$ "$pid"
        return
    fi
    read -r attached active < <(tmux display-message -p -t "$TMUX_PANE" '#{session_attached} #{window_active}' 2>/dev/null)
    [[ $attached != 0 && $active == 1 ]] || return 1
    for client in $(tmux list-clients -t "$TMUX_PANE" -F '#{client_pid}' 2>/dev/null); do
        __done_descends "$client" "$pid" && return 0
    done
    return 1
}

__done_humanize() {
    local h=$(($1 / 3600)) m=$(($1 / 60 % 60)) s=$(($1 % 60)) out=
    ((h)) && out+="${h}h "
    ((m)) && out+="${m}m "
    ((s)) && out+="${s}s"
    REPLY=${out% }
}

__done_check() {
    local s=$? start=${__done_start-} line cmd title message urgency=low
    __done_start=
    [[ -n $start ]] || return $s
    ((EPOCHSECONDS - start >= __done_min_seconds)) || return $s
    line=$(HISTTIMEFORMAT='' history 1)
    [[ $line =~ ^[[:space:]]*[0-9]+\*?[[:space:]]+(.*)$ ]] && cmd=${BASH_REMATCH[1]}
    if [[ $cmd =~ ^git[[:space:]] && ! $cmd =~ ^git[[:space:]]+(push|pull|fetch) ]]; then
        return $s
    fi
    __done_window_focused && return $s
    __done_humanize $((EPOCHSECONDS - start))
    title="Done in $REPLY"
    if ((s)); then
        title="Failed ($s) after $REPLY"
        urgency=critical
    fi
    message="${PWD/#$HOME/\~}/ $cmd"
    [[ -n ${TMUX_PANE-} ]] && message="$(tmux display-message -p -t "$TMUX_PANE" '[#{window_index}]' 2>/dev/null) $message"
    notify-send --hint=int:transient:1 --urgency="$urgency" --icon=utilities-terminal \
        --app-name=bash --expire-time=3000 "$title" "$message" >/dev/null 2>&1
    return $s
}

[[ ${PS0-} == *__done_start* ]] || PS0='${__done_start:$((__done_start=EPOCHSECONDS,0)):0}'"${PS0-}"
[[ " ${PROMPT_COMMAND[*]-} " == *" __done_check "* ]] ||
    PROMPT_COMMAND=("${PROMPT_COMMAND[@]:-}" __done_check)
