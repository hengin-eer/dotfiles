# Starship: installed by mise from the version pinned in .config/mise/global.toml.
install_starship() {
    local mise_command
    local executable

    tool_is_available starship && return 0
    log "Install Starship with mise (version from ~/.config/mise/config.toml)"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command mise install starship
        return 0
    fi
    mise_command=$(command -v mise 2>/dev/null) ||
        die "mise is required to install Starship; install mise first"
    run_tool_command "$mise_command" install starship ||
        die "mise could not install Starship; rerun the installer or run: mise install starship"
    executable=$("$mise_command" which starship 2>/dev/null) ||
        die "mise installed Starship but cannot locate it; run: mise which starship"
    verify_tool starship "$executable"
}
