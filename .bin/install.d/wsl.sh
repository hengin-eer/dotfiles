# Common WSL detection for the installer and the Windows sync command.
is_wsl() {
    [ "$(uname -s)" = Linux ] && uname -r | grep -qi microsoft
}
