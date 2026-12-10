# Shared by Bash, zsh and the installer. Keep repeated sourcing idempotent.
_dotfiles_remove_path() {
    _dotfiles_p=":${PATH:-}:"
    while :; do
        case $_dotfiles_p in
            *:"$1":*) _dotfiles_p="${_dotfiles_p%%:"$1":*}:${_dotfiles_p#*:"$1":}" ;;
            *) break ;;
        esac
    done
    _dotfiles_p="${_dotfiles_p#:}"
    _dotfiles_p="${_dotfiles_p%:}"
    PATH=$_dotfiles_p
    unset _dotfiles_p
}

# Promote entries already added by macOS path_helper or parent shells.
_dotfiles_prepend_path() {
    _dotfiles_remove_path "$1"
    PATH="$1${PATH:+:$PATH}"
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
# Personal profiles may contain packages even when nix comes from the daemon.
_dotfiles_nix_state=${NIX_STATE_HOME:-${XDG_STATE_HOME:-$HOME/.local/state}/nix}
for _dotfiles_bin in /nix/var/nix/profiles/default/bin \
    "$HOME/.nix-profile/bin" "$_dotfiles_nix_state/profile/bin"; do
    [ ! -d "$_dotfiles_bin" ] || _dotfiles_prepend_path "$_dotfiles_bin"
done
# Preserve the position of the NixOS system profile when it is inherited.
if [ -d /run/current-system/sw/bin ]; then
    case ":${PATH:-}:" in
        *:/run/current-system/sw/bin:*) ;;
        *) PATH="${PATH:+$PATH:}/run/current-system/sw/bin" ;;
    esac
fi
_dotfiles_bin=${GOBIN:-${GOPATH:-$HOME/go}/bin}
[ ! -d "$_dotfiles_bin" ] || _dotfiles_prepend_path "$_dotfiles_bin"
_dotfiles_prepend_path "$HOME/.bin"
_dotfiles_prepend_path "$HOME/.local/bin"
# mise shims for non-interactive shells. They come after the Nix profile so
# leftover shims of tools now managed by Nix do not shadow it.
_dotfiles_prepend_path "${MISE_SHIMS_DIR:-${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims}"
DOTFILES_NIX_PROFILE="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles"
_dotfiles_prepend_path "$DOTFILES_NIX_PROFILE/bin"

# Match the system certificate locations used by the official nix.sh.
if [ -z "${NIX_SSL_CERT_FILE:-}" ]; then
    for _dotfiles_cert in "${SSL_CERT_FILE:-}" /etc/ssl/certs/ca-certificates.crt \
        /etc/ssl/ca-bundle.pem /etc/ssl/certs/ca-bundle.crt /etc/pki/tls/certs/ca-bundle.crt \
        "$_dotfiles_nix_state/profile/etc/ssl/certs/ca-bundle.crt" \
        "$_dotfiles_nix_state/profile/etc/ca-bundle.crt" \
        "$HOME/.nix-profile/etc/ssl/certs/ca-bundle.crt" "$HOME/.nix-profile/etc/ca-bundle.crt" \
        /nix/var/nix/profiles/default/etc/ssl/certs/ca-bundle.crt; do
        if [ -f "$_dotfiles_cert" ] && [ -r "$_dotfiles_cert" ]; then
            export NIX_SSL_CERT_FILE="$_dotfiles_cert"
            break
        fi
    done
fi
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
unset _dotfiles_bin _dotfiles_brew _dotfiles_cert _dotfiles_nix_state
unset -f _dotfiles_prepend_path _dotfiles_remove_path

# WSLg normally exports this itself. Restore it in shells that did not inherit it.
if [ -z "${PULSE_SERVER:-}" ] && [ -S /mnt/wslg/PulseServer ] &&
    { [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }; then
    export PULSE_SERVER=unix:/mnt/wslg/PulseServer
fi
