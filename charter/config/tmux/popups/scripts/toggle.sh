#!/usr/bin/env bash
set -euo pipefail

NAME="${1:?Missing popup name}"
INSTANCE="${2:?Missing instance number}"
shift 2
COMMAND="${*:-$SHELL}"

PANE_PATH="${TMUX_POPUP_PATH:-$HOME}"
WIDTH="${TMUX_POPUP_WIDTH:-85%}"
HEIGHT="${TMUX_POPUP_HEIGHT:-85%}"

SESSION_NAME="_popup_${NAME}_${INSTANCE}"
CURRENT_SESSION="$(tmux display-message -p '#{session_name}' 2>/dev/null || echo '')"

if [[ "$CURRENT_SESSION" == "$SESSION_NAME" ]]; then
    tmux detach-client
elif [[ "$CURRENT_SESSION" == _popup_* ]]; then
    # Already in a different popup — switch to the requested session in-place
    tmux has-session -t "$SESSION_NAME" 2>/dev/null || \
        tmux new-session -d -s "$SESSION_NAME" -c "$PANE_PATH" "$COMMAND"
    tmux switch-client -t "$SESSION_NAME"
else
    tmux display-popup \
        -d "$PANE_PATH" \
        -xC -yC \
        -w "$WIDTH" -h "$HEIGHT" \
        -E "tmux new-session -A -s '$SESSION_NAME' -c '$PANE_PATH' '$COMMAND'"
fi
