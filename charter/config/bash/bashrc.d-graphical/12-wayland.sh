__wayland_alive() {
    [[ -n ${WAYLAND_DISPLAY-} ]] || return 1
    if [[ $WAYLAND_DISPLAY == /* ]]; then
        [[ -S $WAYLAND_DISPLAY ]]
    else
        [[ -S $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY ]]
    fi
}

if [[ -n ${XDG_RUNTIME_DIR-} ]] && ! __wayland_alive; then
    if command -v systemctl >/dev/null 2>&1; then
        while IFS='=' read -r __wayland_key __wayland_value; do
            case $__wayland_key in
            WAYLAND_DISPLAY | DISPLAY | NIRI_SOCKET | XDG_CURRENT_DESKTOP | XDG_SESSION_DESKTOP | XDG_SESSION_TYPE)
                export "$__wayland_key=$__wayland_value"
                ;;
            esac
        done < <(systemctl --user show-environment 2>/dev/null)
        unset __wayland_key __wayland_value
    fi
    if ! __wayland_alive; then
        for __wayland_socket in "$XDG_RUNTIME_DIR"/wayland-[0-9]; do
            if [[ -S $__wayland_socket ]]; then
                export WAYLAND_DISPLAY=${__wayland_socket##*/}
                break
            fi
        done
        unset __wayland_socket
    fi
fi

unset -f __wayland_alive
