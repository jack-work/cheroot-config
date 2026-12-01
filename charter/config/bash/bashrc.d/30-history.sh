HISTTIMEFORMAT='%F %T '

__history_append() {
    local s=$?
    history -a
    return $s
}

[[ " ${PROMPT_COMMAND[*]-} " == *" __history_append "* ]] ||
    PROMPT_COMMAND=("${PROMPT_COMMAND[@]:-}" __history_append)
