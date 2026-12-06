#!/usr/bin/env bash

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

get_tmux_option() {
    local option="$1"
    local default_value="$2"
    local option_value
    option_value=$(tmux show-option -gqv "$option")
    if [ -z "$option_value" ]; then
        echo "$default_value"
    else
        echo "$option_value"
    fi
}

# Get global settings
WIDTH=$(get_tmux_option "@popups-width" "85%")
HEIGHT=$(get_tmux_option "@popups-height" "85%")

# Export for toggle script
export TMUX_POPUP_WIDTH="$WIDTH"
export TMUX_POPUP_HEIGHT="$HEIGHT"

# Parse all @popups-* options and create bindings
while read -r option value; do
    # Skip if not a popup option or if it's a global setting
    [[ "$option" =~ ^@popups-(width|height)$ ]] && continue
    [[ ! "$option" =~ ^@popups- ]] && continue

    # Extract popup name from option (e.g., @popups-claude -> claude)
    name="${option#@popups-}"

    # Remove surrounding quotes from value
    value="${value%\"}"
    value="${value#\"}"
    value="${value%\'}"
    value="${value#\'}"

    # Parse key:command from value
    key="${value%%:*}"
    cmd="${value#*:}"

    # Default command to $SHELL if empty
    [[ -z "$cmd" ]] && cmd="\$SHELL"

    # Create key table and bindings
    tmux bind-key "$key" switch-client -T "popup_${name}"

    for i in {1..9}; do
        tmux bind-key -T "popup_${name}" "$i" run-shell \
            "TMUX_POPUP_PATH=\"#{pane_current_path}\" TMUX_POPUP_WIDTH=\"$WIDTH\" TMUX_POPUP_HEIGHT=\"$HEIGHT\" \"$CURRENT_DIR/scripts/toggle.sh\" \"$name\" \"$i\" $cmd"
    done

done < <(tmux show-options -g 2>/dev/null | grep '^@popups-')
