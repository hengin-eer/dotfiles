# GitHub credentials stay local (hosts.yml is not managed), so only point at
# the sign-in when gh has not been logged in yet. Git itself uses SSH, so no
# git credential helper is set up here (see README for HTTPS).
warn_mise_gh_helper() {
    local mise_dir="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
    local helper
    local gh_command="/gh[\"']?([[:space:]]|$)"

    while IFS= read -r helper; do
        [[ $helper =~ $gh_command ]] || continue
        case "$helper" in
        *"$mise_dir"/installs/*/gh* | *"$mise_dir"/shims/gh* | */mise/installs/*/gh* | */mise/shims/gh*)
            printf 'warning: ~/.gitconfig refers to a mise-managed gh credential helper; update it with GH_PATH=gh gh auth setup-git\n' >&2
            return 0
            ;;
        esac
    done < <(git config --file "$HOME/.gitconfig" --get-regexp '^credential(\..+)?\.helper$' 2>/dev/null || true)
}

print_gh_next_steps() {
    local hosts="${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}/hosts.yml"

    [ ! -s "$hosts" ] || return 0
    log "Next: sign in to GitHub with gh:"
    log "  gh auth login"
}
