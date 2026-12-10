# Run the mise from the dotfiles Nix profile, even if an older one exists.
install_mise_tools() {
    local mise="$DOTFILES_NIX_PROFILE/bin/mise"

    log "Install mise tools from ~/.config/mise/config.toml"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command "$mise" -C "$HOME" install
        print_command "$mise" -C "$HOME" reshim
    else
        run_tool_command "$mise" -C "$HOME" install </dev/null ||
            die "mise could not install its tools; fix the reported error and rerun the installer"
        # Repoint existing shims even if all requested versions were already installed.
        run_tool_command "$mise" -C "$HOME" reshim </dev/null || die "mise could not refresh its shims"
    fi
}
