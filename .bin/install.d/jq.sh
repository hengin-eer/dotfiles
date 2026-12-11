run_jq() {
    # A mise shim can install its tool on first use, even for --version.
    MISE_NOT_FOUND_AUTO_INSTALL=false jq "$@"
}
