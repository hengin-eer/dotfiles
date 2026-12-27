# Installed only with --with-wsl-mtu. A systemd service keeps the WSL network
# MTU large enough for Tailscale (see docs/herdr-remote.md). It runs as root, so
# root-owned copies are installed instead of links into this repository.

install_wsl_mtu() {
    local source_dir="$DOTDIR/system/wsl-mtu"
    local name=dotfiles-wsl-mtu

    if ! is_wsl; then
        log "Skip the WSL MTU service: not running on WSL"
        return 0
    fi
    [ -d "${DOTFILES_SYSTEMD_RUNTIME_DIR:-/run/systemd/system}" ] ||
        die "--with-wsl-mtu requires systemd; set systemd=true under [boot] in /etc/wsl.conf and restart WSL"
    command -v sudo >/dev/null 2>&1 || die "--with-wsl-mtu requires sudo"

    log "Install the WSL MTU service: $name.service (sudo)"
    run sudo install -m 0755 "$source_dir/$name" "/usr/local/sbin/$name"
    run sudo install -m 0644 "$source_dir/$name.service" "/etc/systemd/system/$name.service"
    run sudo systemctl daemon-reload
    run sudo systemctl enable "$name.service"
    # restart also applies an updated script when the service is already running.
    run sudo systemctl restart "$name.service"
}
