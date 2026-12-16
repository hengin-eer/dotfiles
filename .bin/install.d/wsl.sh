# Common WSL detection for the installer and the Windows sync command.
is_wsl() {
    [ "$(uname -s)" = Linux ] && uname -r | grep -qi microsoft
}

# Print a Windows user environment variable that holds a directory, such as
# USERPROFILE or LOCALAPPDATA, as a WSL path.
windows_env_dir() {
    local name=$1 output line value= directory

    # cmd /u writes UTF-16LE to a pipe, preserving non-ASCII profile names.
    output=$(cmd.exe /d /u /c "set $name" 2>/dev/null |
        iconv -f UTF-16LE -t UTF-8) || return 1
    while IFS= read -r line; do
        line=${line%$'\r'}
        # cmd's set also prints variables that start with NAME.
        [ "$(printf '%s' "${line%%=*}" | tr '[:lower:]' '[:upper:]')" = "$name" ] || continue
        value=${line#*=}
        break
    done <<< "$output"
    case "$value" in
        [a-zA-Z]:\\*) ;;
        *) return 1 ;;
    esac
    directory=$(wslpath -u "$value") || return 1
    [ -d "$directory" ] || return 1
    printf '%s\n' "${directory%/}"
}
