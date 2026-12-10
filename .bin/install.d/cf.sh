# Cloudflare CLI: follow the npm latest tag on every installer run.
install_cf() {
    local executable="$PNPM_HOME/bin/cf"
    local nix_bin="$DOTFILES_NIX_PROFILE/bin"
    local -a node_path=(env "PATH=$nix_bin:$PATH")
    # Allow cf itself immediately after publication to follow the latest tag.
    # Dependencies still have to meet pnpm's configured release age.
    local -a pnpm_install=("$nix_bin/pnpm" --config.global-bin-dir="$PNPM_HOME/bin"
        --config.engine-strict=true --config.minimum-release-age-exclude=cf add --global cf@latest)

    log "Install or update Cloudflare CLI (cf) with pnpm"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command "${node_path[@]}" "${pnpm_install[@]}"
        print_command "${node_path[@]}" "$executable" --version
        return 0
    fi
    if ! run_tool_command "${node_path[@]}" "${pnpm_install[@]}" </dev/null; then
        printf 'warning: pnpm could not install or update cf@latest; continuing\n' >&2
    elif [ ! -x "$executable" ] ||
        ! run_tool_command "${node_path[@]}" "$executable" --version </dev/null >/dev/null; then
        printf 'warning: could not run cf with Nix-managed Node.js at %s; continuing\n' "$executable" >&2
    else
        log "cf is available: $executable"
    fi
}
