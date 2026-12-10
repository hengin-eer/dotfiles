# Login shells set up PATH in .zprofile, after the system profile.
if [[ ! -o login ]]; then
    case ":${PATH:-}:" in
        *":${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles/bin:"*) ;;
        *) [ ! -f "$HOME/.config/shell/path.sh" ] || . "$HOME/.config/shell/path.sh" ;;
    esac
fi
