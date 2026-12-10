# Cloudflare CLI: follow the npm latest tag on every installer run.
install_cf() {
    local executable="$PNPM_HOME/bin/cf"
    local -a mise_exec=(env MISE_ACTIVATE_AGGRESSIVE=1 mise -C "$HOME" exec node pnpm --)
    # Allow cf itself immediately after publication to follow the latest tag.
    # Dependencies still have to meet pnpm's configured release age.
    local -a pnpm_install=(pnpm --config.global-bin-dir="$PNPM_HOME/bin"
        --config.engine-strict=true --config.minimum-release-age-exclude=cf add --global cf@latest)

    log "Install or update Cloudflare CLI (cf) with pnpm"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command mise -C "$HOME" install node pnpm
        print_command "${mise_exec[@]}" "${pnpm_install[@]}"
        return 0
    fi
    if ! run_tool_command mise -C "$HOME" install node pnpm </dev/null; then
        printf 'warning: mise could not install Node.js and pnpm for cf; continuing\n' >&2
    elif ! run_tool_command "${mise_exec[@]}" "${pnpm_install[@]}" </dev/null; then
        printf 'warning: pnpm could not install or update cf@latest; continuing\n' >&2
    elif [ ! -x "$executable" ] ||
        ! run_tool_command "${mise_exec[@]}" "$executable" --version </dev/null >/dev/null; then
        printf 'warning: could not run cf with mise-managed Node.js at %s; continuing\n' "$executable" >&2
    else
        log "cf is available: $executable"
    fi
}
