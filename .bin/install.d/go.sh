# Go: installed by mise. .config/mise/global.toml asks for "latest", so each
# installer run adds the newest release when it is not present yet.
# A go that is already on PATH from outside mise (for example Homebrew) is
# reused.

# Go has no --version flag, so tool_is_available and verify_tool cannot be used.
go_starts() {
    "$1" version >/dev/null 2>&1
}

# Succeed when go on PATH comes from somewhere other than mise. mise-managed
# go is always handed to `mise install`, which picks up new releases.
go_is_external() {
    local candidate
    local data_dir="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"

    candidate=$(command -v go 2>/dev/null) || return 1
    case "$candidate" in
    "$data_dir"/*) return 1 ;;
    esac
    go_starts "$candidate" ||
        die "go is on PATH but cannot start: $candidate; repair or remove it, then rerun the installer"
    log "go is already available: $candidate"
}

install_go() {
    local mise_command
    local executable

    go_is_external && return 0
    log "Install Go with mise (version from ~/.config/mise/config.toml)"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command mise install go
        return 0
    fi
    mise_command=$(command -v mise 2>/dev/null) ||
        die "mise is required to install Go; install mise first"
    run_tool_command "$mise_command" install go ||
        die "mise could not install Go; rerun the installer or run: mise install go"
    executable=$("$mise_command" which go 2>/dev/null) ||
        die "mise installed Go but cannot locate it; run: mise which go"
    go_starts "$executable" ||
        die "go was installed but cannot start: $executable"
    log "go is available: $executable"
}
