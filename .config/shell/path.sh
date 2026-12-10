# Shared by Bash, zsh and the installer. Keep repeated sourcing idempotent.
# Move $1 to the front of PATH (remove every existing occurrence first), so that
# entries put at the end by macOS path_helper (/etc/paths.d/homebrew) are promoted.
_dotfiles_prepend_path() {
    _dotfiles_p=":${PATH:-}:"
    while :; do
        case $_dotfiles_p in
            *:"$1":*) _dotfiles_p="${_dotfiles_p%%:"$1":*}:${_dotfiles_p#*:"$1":}" ;;
            *) break ;;
        esac
    done
    _dotfiles_p="${_dotfiles_p#:}"
    _dotfiles_p="${_dotfiles_p%:}"
    PATH="$1${_dotfiles_p:+:$_dotfiles_p}"
    unset _dotfiles_p
}

# Homebrew: Apple Silicon and Intel installations (also non-login shells).
for _dotfiles_bin in /usr/local/sbin /usr/local/bin /opt/homebrew/sbin /opt/homebrew/bin; do
    [ ! -d "$_dotfiles_bin" ] || _dotfiles_prepend_path "$_dotfiles_bin"
done
# mise shims: tools from ~/.config/mise/config.toml for shells that do not run
# `mise activate` (scripts, editors, agents, ssh commands). Interactive shells
# still activate mise in .bashrc/.zshrc, which puts its install paths first.
_dotfiles_prepend_path "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"
_dotfiles_prepend_path "$HOME/.bin"
_dotfiles_prepend_path "$HOME/.local/bin"
export PATH
# Forget cached command locations (e.g. /usr/bin/make) when re-sourced interactively.
hash -r 2>/dev/null || :
unset _dotfiles_bin
unset -f _dotfiles_prepend_path

# WSLg normally exports this itself. Restore it in shells that did not inherit it.
if [ -z "${PULSE_SERVER:-}" ] && [ -S /mnt/wslg/PulseServer ] &&
    { [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }; then
    export PULSE_SERVER=unix:/mnt/wslg/PulseServer
fi
