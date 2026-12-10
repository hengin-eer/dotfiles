# Vite+ (vp): https://viteplus.dev
# The official installer places vp in ~/.local/share/vite-plus and writes
# ~/.config/vite-plus/env, which the managed Bash and zsh files load. Variables
# that would move those directories are unset for the installer.
# VP_SELF_SETUP_NO_MODIFY_PATH keeps it from appending to shell profiles, which
# are links into this repository. Node.js and package managers stay with mise.
# Set VP_VERSION to pin a release; the default is the latest release.

VITE_PLUS_INSTALLER_URL=${VITE_PLUS_INSTALLER_URL:-https://vite.plus}

install_vite_plus() {
    local executable="$HOME/.local/share/vite-plus/bin/vp"

    tool_is_available vp && return 0
    # The installer's PATH does not include the Vite+ bin directory.
    # ~/.vite-plus is the layout of older installations.
    if [ -x "$executable" ]; then
        tool_is_available "$executable"
        return
    fi
    if [ -x "$HOME/.vite-plus/bin/vp" ]; then
        tool_is_available "$HOME/.vite-plus/bin/vp"
        return
    fi
    # CI=1 stops the installer from reading prompts from the terminal.
    run_official_installer vite-plus "$VITE_PLUS_INSTALLER_URL" \
        -u VP_HOME -u VP_BIN_DIR -u VP_DATA_DIR -u VP_CACHE_DIR \
        -u XDG_DATA_HOME -u XDG_CONFIG_HOME \
        CI=1 VP_NODE_MANAGER=no VP_PM_MANAGER=no VP_SELF_SETUP_NO_MODIFY_PATH=1 \
        -- bash </dev/null
    verify_tool vp "$executable"
}
