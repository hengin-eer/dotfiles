# herdr-core (hc): https://releases.herdr.dev
# Installed only with --with-herdr-core. The official installer places
# herdr-core in ~/.local/bin and links hc beside it when no other hc exists.
# There are no GitHub releases, so mise cannot pin it; after installation,
# herdr-app and `hc update` keep it up to date. Set HC_VERSION to install a
# specific version instead of the latest release.

HERDR_CORE_INSTALLER_URL=${HERDR_CORE_INSTALLER_URL:-https://releases.herdr.dev/core/install.sh}

install_herdr_core() {
    local bin_dir="$HOME/.local/bin"

    tool_is_available herdr-core && return 0
    run_official_installer herdr-core "$HERDR_CORE_INSTALLER_URL" \
        HC_INSTALL_DIR="$bin_dir" -- sh
    verify_tool herdr-core "$bin_dir/herdr-core"
}
