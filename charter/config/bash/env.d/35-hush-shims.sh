if [ -z "$IN_NIX_SHELL" ] && [ -d "$HOME/.local/state/hush/bin" ]; then
    path_prepend "$HOME/.local/state/hush/bin"
fi
