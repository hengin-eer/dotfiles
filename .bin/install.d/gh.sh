# GitHub CLI: installed by mise from the version pinned in
# .config/mise/global.toml (linked to ~/.config/mise/config.toml). The aqua
# registry backend verifies the release checksum on macOS and Linux alike.
# A gh that is already on PATH from outside mise (for example Homebrew) is
# reused. Authentication stays manual; see print_gh_next_steps.

gh_mise_data_dir() {
    printf '%s\n' "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
}

# Succeed when gh on PATH comes from somewhere other than mise. mise-managed
# gh is always handed to `mise install`, which is a no-op when the pinned
# version is present and installs it after the version is bumped.
gh_is_external() {
    local candidate
    local data_dir

    candidate=$(command -v gh 2>/dev/null) || return 1
    data_dir=$(gh_mise_data_dir)
    case "$candidate" in
    "$data_dir"/*) return 1 ;;
    esac
    tool_is_available gh
}

install_gh() {
    local mise_command
    local executable

    gh_is_external && return 0
    log "Install gh with mise (version from ~/.config/mise/config.toml)"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command mise install gh
        return 0
    fi
    mise_command=$(command -v mise 2>/dev/null) ||
        die "mise is required to install gh; rerun without --skip-tools or install mise first"
    run_tool_command "$mise_command" install gh ||
        die "mise could not install gh; rerun the installer or run: mise install gh"
    executable=$("$mise_command" which gh 2>/dev/null) ||
        die "mise installed gh but cannot locate it; run: mise which gh"
    verify_tool gh "$executable"
}

# GitHub credentials stay local (hosts.yml is not managed), so only point at
# the manual steps when gh has not been logged in yet. `gh auth setup-git`
# writes the absolute path of the running gh into ~/.gitconfig, which for mise
# is a versioned directory that disappears after an upgrade; GH_PATH=gh makes
# it write `!gh auth git-credential`, resolved through PATH (the mise shim).
print_gh_next_steps() {
    local hosts="${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}/hosts.yml"

    [ ! -s "$hosts" ] || return 0
    log "Next: sign in to GitHub and let git use gh for HTTPS credentials:"
    log "  gh auth login"
    log "  GH_PATH=gh gh auth setup-git"
}
