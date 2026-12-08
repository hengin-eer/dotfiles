# Antigravity CLI (agy): https://antigravity.google/docs/install
# The official installer places agy in the directory given by --dir, and agy
# keeps itself up to date. Sign in with a Google account on first launch.
#
# The installer ends with "agy install", which edits shell profiles to add PATH
# and rewrite agy aliases. The profiles here are links into this repository and
# ~/.local/bin is already on PATH through ~/.config/shell/path.sh, so the
# installer runs with a temporary HOME that is discarded afterwards.

ANTIGRAVITY_INSTALLER_URL=${ANTIGRAVITY_INSTALLER_URL:-https://antigravity.google/cli/install.sh}

install_antigravity() {
    local bin_dir="$HOME/.local/bin"

    tool_is_available agy && return 0
    run_official_installer antigravity "$ANTIGRAVITY_INSTALLER_URL" \
        HOME=@STAGING@/home ZDOTDIR=@STAGING@/home \
        XDG_CONFIG_HOME=@STAGING@/home/.config \
        -- bash --dir "$bin_dir" </dev/null
    verify_tool agy "$bin_dir/agy"
}
