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

# Locate Homebrew without running `brew` (it may not be on PATH yet, and forking is slow).
_dotfiles_brew=
for _dotfiles_bin in "${HOMEBREW_PREFIX:-}" /opt/homebrew /usr/local \
    /home/linuxbrew/.linuxbrew "$HOME/.linuxbrew"; do
    if [ -n "$_dotfiles_bin" ] && [ -x "$_dotfiles_bin/bin/brew" ]; then
        _dotfiles_brew=$_dotfiles_bin
        break
    fi
done

# Prepended in reverse order: the last one ends up first.
for _dotfiles_bin in /usr/local/sbin /usr/local/bin; do
    [ ! -d "$_dotfiles_bin" ] || _dotfiles_prepend_path "$_dotfiles_bin"
done
if [ -n "$_dotfiles_brew" ]; then
    [ ! -d "$_dotfiles_brew/sbin" ] || _dotfiles_prepend_path "$_dotfiles_brew/sbin"
    _dotfiles_prepend_path "$_dotfiles_brew/bin"
    # Homebrew installs GNU make as `gmake`; gnubin exposes it as `make`.
    [ ! -d "$_dotfiles_brew/opt/make/libexec/gnubin" ] ||
        _dotfiles_prepend_path "$_dotfiles_brew/opt/make/libexec/gnubin"
fi
# pnpm 12 puts global executables in bin/. Keep the older location available.
export PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
_dotfiles_prepend_path "$PNPM_HOME"
_dotfiles_prepend_path "$PNPM_HOME/bin"
# mise shims: tools from ~/.config/mise/config.toml for shells that do not run
# `mise activate` (scripts, editors, agents, ssh commands). Interactive shells
# still activate mise in .bashrc/.zshrc, which puts its install paths first.
_dotfiles_prepend_path "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"
_dotfiles_prepend_path "$HOME/.bin"
_dotfiles_prepend_path "$HOME/.local/bin"
# Docker Desktop's user-level CLI directory (e.g. docker-compose). Appended so it
# never shadows other installations.
if [ -d "$HOME/.docker/bin" ]; then
    case ":$PATH:" in
        *:"$HOME/.docker/bin":*) ;;
        *) PATH="$PATH:$HOME/.docker/bin" ;;
    esac
fi
export PATH
# Forget cached command locations (e.g. /usr/bin/make) when re-sourced interactively.
hash -r 2>/dev/null || :
unset _dotfiles_bin _dotfiles_brew
unset -f _dotfiles_prepend_path

# WSLg normally exports this itself. Restore it in shells that did not inherit it.
if [ -z "${PULSE_SERVER:-}" ] && [ -S /mnt/wslg/PulseServer ] &&
    { [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }; then
    export PULSE_SERVER=unix:/mnt/wslg/PulseServer
fi
