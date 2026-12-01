# Claude Code: https://code.claude.com/docs/en/setup
# The native installer places the launcher at ~/.local/bin/claude and keeps
# Claude Code up to date by itself. Authentication is done on first launch.
# Set CLAUDE_CODE_RELEASE to stable, latest or a version such as 2.1.0.

CLAUDE_INSTALLER_URL=${CLAUDE_INSTALLER_URL:-https://claude.ai/install.sh}
CLAUDE_CODE_RELEASE=${CLAUDE_CODE_RELEASE:-stable}

check_claude_config_dir() {
    local directory="$HOME/.claude"

    if [ -L "$directory" ] || { [ -e "$directory" ] && [ ! -d "$directory" ]; }; then
        die "expected a real directory at $directory for Claude Code settings and state"
    fi
}

configure_claude_code() {
    local template="$DOTDIR/.claude/settings.json"
    local settings="$HOME/.claude/settings.json"

    if [ ! -e "$settings" ] && [ ! -L "$settings" ]; then
        install_writable_config .claude/settings.json cat "$template"
        return
    fi
    [ -f "$settings" ] || die "cannot read Claude Code settings file: $settings"

    if ! "$JQ_COMMAND" --version >/dev/null 2>&1; then
        printf 'warning: jq is unavailable; install jq and rerun to merge existing Claude Code settings: %s\n' "$settings" >&2
        return
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        log "Merge Claude Code defaults and status line into: $settings"
        return
    fi

    install_writable_config .claude/settings.json "$JQ_COMMAND" -ne \
        --slurpfile defaults "$template" --slurpfile personal "$settings" '
        if ($personal | length) != 1 or ($personal[0] | type) != "object" then
            error("expected a JSON object in each Claude Code settings file")
        else
            $defaults[0] * $personal[0] | .statusLine = $defaults[0].statusLine
        end
    '
}

print_wsl_voice_setup() {
    [ "$OS" = Linux ] || return 0
    if [ -z "${WSL_DISTRO_NAME:-}" ] &&
        ! grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
        return 0
    fi
    log "WSL voice input requires WSLg and Windows microphone access."
    if command -v apt-get >/dev/null 2>&1; then
        log "  Ubuntu/Debian: sudo apt install pulseaudio-utils sox libsox-fmt-pulse libasound2-plugins"
    else
        log "  Install PulseAudio client tools, SoX with PulseAudio support, and the ALSA PulseAudio plugin."
    fi
    log "  Check pactl list short sources, then use /voice in Claude Code or a supported Codex CLI build."
}

install_claude_code() {
    tool_is_available claude && return 0
    run_official_installer claude "$CLAUDE_INSTALLER_URL" \
        -- bash "$CLAUDE_CODE_RELEASE"
    verify_tool claude "$HOME/.local/bin/claude"
}
