# PATH is needed in login shells, including non-interactive ones.
[ ! -f "$HOME/.config/shell/path.sh" ] || . "$HOME/.config/shell/path.sh"

# Vite+ bin (https://viteplus.dev)
[ ! -f "$HOME/.config/vite-plus/env" ] || . "$HOME/.config/vite-plus/env"
