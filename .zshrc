[ ! -f "$HOME/.bash_aliases" ] || . "$HOME/.bash_aliases"
export EDITOR=vim

# Vite+ bin (https://viteplus.dev)
[ ! -f "$HOME/.config/vite-plus/env" ] || . "$HOME/.config/vite-plus/env"

# The system zshrc can add Nix daemon paths after .zprofile.
if [[ -o login ]]; then
    [ ! -f "$HOME/.config/shell/path.sh" ] || . "$HOME/.config/shell/path.sh"
fi

if command -v starship >/dev/null 2>&1; then
    eval "$(starship init zsh)"
fi
