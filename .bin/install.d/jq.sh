# jq: installed by mise from the version pinned in .config/mise/global.toml.
JQ_COMMAND=jq

run_jq() {
    # A mise shim can install its tool on first use, even for --version.
    MISE_NOT_FOUND_AUTO_INSTALL=false "$JQ_COMMAND" "$@"
}

install_jq() {
    local executable

    if run_jq --version >/dev/null 2>&1; then
        log "jq is already available: $(command -v jq)"
        return 0
    fi
    log "Install jq with mise (version from ~/.config/mise/config.toml)"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command mise install jq
        return 0
    fi
    if run_tool_command mise install jq &&
        executable=$(mise which jq 2>/dev/null) &&
        "$executable" --version >/dev/null 2>&1; then
        # Use the installed binary directly even if a broken shim still leads PATH.
        JQ_COMMAND=$executable
        log "jq is available: $executable"
    else
        printf 'warning: mise did not provide a working jq; retry with: mise install jq\n' >&2
    fi
}
