clipcopy() {
    local encoded
    if (($#)); then
        encoded=$(printf '%s' "$*" | base64 -w0)
    elif [[ ! -t 0 ]]; then
        encoded=$(base64 -w0)
    else
        echo "Usage: echo text | clipcopy  OR  clipcopy 'text'" >&2
        return 1
    fi
    printf '\e]52;c;%s\a' "$encoded" >/dev/tty
}
