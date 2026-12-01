__figaro_prompt_refresh() {
    local s=$? run=${XDG_RUNTIME_DIR:-/run/user/$UID}/figaro bindings='' raw segment
    unset FIGARO_PROMPT
    type -P figaro >/dev/null && [[ -d $run ]] || return $s
    if [[ -z ${FIGARO_ARIA-} ]]; then
        [[ -r $run/bindings.json ]] && read -r -d '' bindings <"$run/bindings.json"
        [[ $bindings =~ [^0-9]$$[^0-9] ]] || return $s
    fi
    { raw=$(figaro status --json); } </dev/null 2>/dev/null
    [[ -n $raw ]] || return $s
    segment=$(
        jq -r 'select(.id) | [
                 (.handle // .id),
                 (if   .frozen            then "❄"
                  elif .state == "active" then "●"
                  elif .state == "idle"   then "◐"
                  else                         "○" end),
                 (if (.context_limit // 0) > 0
                  then "\((.context_tokens * 1000 / .context_limit | round) / 10)%"
                  else empty end)
               ] | join(" ")' <<<"$raw" 2>/dev/null
    )
    [[ -n $segment ]] && export FIGARO_PROMPT=$segment
    return $s
}

[[ ${PROMPT_COMMAND-}${STARSHIP_PROMPT_COMMAND-} == *__figaro_prompt_refresh* ]] ||
    PROMPT_COMMAND=${PROMPT_COMMAND:+$PROMPT_COMMAND;}__figaro_prompt_refresh
