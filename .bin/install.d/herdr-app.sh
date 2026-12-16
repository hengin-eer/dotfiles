# Herdr app (herdr-app): https://releases.herdr.dev
# Installed only with --with-herdr-app, then kept up to date by the app.
# - WSL: the Windows app, through PowerShell, into
#   %LOCALAPPDATA%\Programs\herdr-app. Its settings live on the Windows side.
# - macOS and Linux: the official install.sh (Herdr.app or ~/.local/share).
# The official installers also add herdr-core when none is there yet; inside
# WSL use --with-herdr-core, or let the app's Setup install it in the distro.
# settings.json is merged like Claude Code's: the repository supplies
# defaults and existing personal values win. On WSL it also selects the
# current distro ("wsl") so that the app starts in WSL mode.

HERDR_APP_INSTALLER_URL=${HERDR_APP_INSTALLER_URL:-https://releases.herdr.dev/app/install.sh}
HERDR_APP_WINDOWS_INSTALLER_URL=${HERDR_APP_WINDOWS_INSTALLER_URL:-https://releases.herdr.dev/app/install.ps1}

install_herdr_app() {
    if is_wsl; then
        install_herdr_app_windows
        return
    fi
    tool_is_available herdr-app && return 0
    if [ "$OS" = Darwin ] && [ "$(uname -m)" = x86_64 ] &&
        [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" != 1 ]; then
        printf 'warning: herdr-app has no build for Intel Macs; skipping it\n' >&2
        return 0
    fi
    run_official_installer herdr-app "$HERDR_APP_INSTALLER_URL" -- sh
    verify_tool herdr-app "$HOME/.local/bin/herdr-app"
}

# WSL reaches Windows only through interop and Windows directories on PATH.
require_windows_commands() {
    local command

    for command in "$@"; do
        command -v "$command" >/dev/null 2>&1 ||
            die "$command is not on PATH; enable WSL interop and appendWindowsPath in /etc/wsl.conf, then restart WSL"
    done
}

install_herdr_app_windows() {
    local local_app_data executable

    require_windows_commands cmd.exe wslpath powershell.exe
    local_app_data=$(windows_env_dir LOCALAPPDATA) ||
        die 'cannot find %LOCALAPPDATA% from WSL; check cmd.exe and wslpath'
    executable="$local_app_data/Programs/herdr-app/herdr-app.exe"
    if [ -x "$executable" ]; then
        log "herdr-app is already available on Windows: $executable"
        return 0
    fi
    log "Install herdr-app on Windows with the official installer: $HERDR_APP_WINDOWS_INSTALLER_URL"
    # Invoke-RestMethod downloads the whole script before it runs.
    run powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \
        "& { \$script = Invoke-RestMethod '$HERDR_APP_WINDOWS_INSTALLER_URL'; Invoke-Expression \$script }" ||
        die 'the official herdr-app installer failed; rerun it or install herdr-app manually'
    [ "$DRY_RUN" -eq 0 ] || return 0
    [ -x "$executable" ] || die "herdr-app was not installed at $executable"
    log "herdr-app is available on Windows: $executable"
}

configure_herdr_app() {
    local template="$DOTDIR/.config/herdr-app/settings.json"
    local directory settings distro=

    if is_wsl; then
        require_windows_commands cmd.exe wslpath
        directory=$(windows_env_dir USERPROFILE) ||
            die 'cannot find %USERPROFILE% from WSL; check cmd.exe and wslpath'
        directory="$directory/.config/herdr-app"
        distro=${WSL_DISTRO_NAME:-}
        [ -n "$distro" ] ||
            printf 'warning: WSL_DISTRO_NAME is empty; choose this distro in herdr-app Settings > Machines\n' >&2
    else
        directory=${HERDR_APP_HOME:-$HOME/.config/herdr-app}
    fi
    settings="$directory/settings.json"
    if [ -L "$settings" ] || { [ -e "$settings" ] && [ ! -f "$settings" ]; }; then
        die "expected a regular herdr-app settings file at $settings"
    fi
    if ! run_jq --version >/dev/null 2>&1; then
        printf 'warning: jq is unavailable; install jq and rerun to merge herdr-app settings: %s\n' "$settings" >&2
        return 0
    fi
    run mkdir -p "$directory"
    if [ ! -e "$settings" ]; then
        install_writable_file "$settings" herdr-app/settings.json run_jq -n \
            --slurpfile defaults "$template" --arg distro "$distro" '
            $defaults[0] | if $distro == "" then . else .wsl = $distro end
        '
        return
    fi
    install_writable_file "$settings" herdr-app/settings.json run_jq -n \
        --slurpfile defaults "$template" --slurpfile personal "$settings" --arg distro "$distro" '
        if ($personal | length) != 1 or ($personal[0] | type) != "object" then
            error("expected a JSON object in each herdr-app settings file")
        else
            ($defaults[0] | if $distro == "" then . else .wsl = $distro end) * $personal[0]
        end
    '
}
