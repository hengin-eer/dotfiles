#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
DEBUG=0
BACKUP_DIR=
LEGACY_CONFIG=0
LEGACY_BIN=0
INSTALL_TOOLS=1
INSTALL_HERDR_CORE=0
INSTALL_HERDR_APP=0
INSTALL_WSL_MTU=0

usage() {
    cat <<'EOF'
Usage: install.sh [--dry-run] [--debug] [--skip-tools] [--with-herdr-core] [--with-herdr-app] [--with-wsl-mtu] [--help]

Install the explicitly managed dotfiles into the current user's home, then
install the command-line tools pinned in flake.lock into a dedicated Nix
profile, then install the configured mise tools. Install Claude Code, Codex, Antigravity CLI (agy) and Vite+ (vp)
with their official installers, update Cloudflare CLI (cf) with pnpm,
and install the agent skills listed in agent-skills.json.

Options:
  -n, --dry-run  Print changes without modifying files
  -d, --debug    Print each shell command while it runs
      --skip-tools   Skip Nix, mise tools, other optional tools and skills
      --with-herdr-core
                     Also install herdr-core (hc) with its official installer;
                     --skip-tools takes precedence
      --with-herdr-app
                     Also install the Herdr app (the Windows app on WSL) and
                     merge its settings.json; --skip-tools skips the install only
      --with-wsl-mtu
                     Also install a systemd service (needs sudo) that keeps the
                     WSL network MTU large enough for Tailscale; WSL only
  -h, --help     Show this help
EOF
}

log() {
    printf '%s\n' "$*"
}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

print_command() {
    printf '  +'
    printf ' %q' "$@"
    printf '\n'
}

run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command "$@"
    else
        "$@"
    fi
}

canonical_path() {
    local path=$1
    local directory
    local suffix
    local part

    directory=$(dirname "$path")
    suffix=$(basename "$path")
    while [ ! -d "$directory" ]; do
        [ "$directory" != / ] || die "cannot resolve parent directory: $path"
        part=$(basename "$directory")
        suffix="$part/$suffix"
        directory=$(dirname "$directory")
    done
    directory=$(cd "$directory" 2>/dev/null && pwd -P) || return 1
    printf '%s/%s\n' "${directory%/}" "$suffix"
}

resolved_link() {
    local path=$1
    local target

    target=$(readlink "$path") || return 1
    case "$target" in
    /*) ;;
    *) target=$(dirname "$path")/$target ;;
    esac
    canonical_path "$target"
}

link_points_to() {
    local destination=$1
    local source=$2
    local current

    [ -L "$destination" ] || return 1
    current=$(resolved_link "$destination") || return 1
    [ "$current" = "$(canonical_path "$source")" ]
}

ensure_backup_dir() {
    if [ -z "$BACKUP_DIR" ]; then
        BACKUP_DIR="$HOME/.dotbackup/$(date '+%Y%m%d-%H%M%S')"
        if [ -e "$BACKUP_DIR" ]; then
            BACKUP_DIR="$BACKUP_DIR-$$"
        fi
    fi
    run mkdir -p "$BACKUP_DIR"
}

backup_to() {
    local source=$1
    local relative_path=$2
    local destination

    [ -e "$source" ] || [ -L "$source" ] || return 0
    ensure_backup_dir
    destination="$BACKUP_DIR/$relative_path"
    log "Back up: $source -> $destination"
    run mkdir -p "$(dirname "$destination")"
    run mv "$source" "$destination"
}

backup_home_path() {
    local path=$1
    local relative_path=${path#"$HOME"/}

    [ "$relative_path" != "$path" ] ||
        die "refusing to back up a path outside HOME: $path"
    backup_to "$path" "$relative_path"
}

link_path() {
    local source=$1
    local destination=$2

    if [ ! -e "$source" ]; then
        die "managed source does not exist: $source"
    fi

    if link_points_to "$destination" "$source"; then
        log "Already linked: $destination"
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        case "$destination" in
        "$HOME/.config/"*)
            if [ "$LEGACY_CONFIG" -eq 1 ]; then
                log "Link: $destination -> $source"
                print_command ln -s "$source" "$destination"
                return 0
            fi
            ;;
        "$HOME/.bin/"*)
            if [ "$LEGACY_BIN" -eq 1 ]; then
                log "Link: $destination -> $source"
                print_command ln -s "$source" "$destination"
                return 0
            fi
            ;;
        esac
    fi

    if [ -e "$destination" ] || [ -L "$destination" ]; then
        backup_home_path "$destination"
    fi

    log "Link: $destination -> $source"
    run mkdir -p "$(dirname "$destination")"
    run ln -s "$source" "$destination"
}

move_config_entry() {
    local source=$1
    local relative_path=${source#"$DOTDIR/.config/"}
    local destination="$HOME/.config/$relative_path"

    [ "$relative_path" != "$source" ] ||
        die "refusing to migrate a path outside the repository config: $source"
    if [ "$DRY_RUN" -eq 0 ] &&
        { [ -e "$destination" ] || [ -L "$destination" ]; }; then
        die "config migration destination already exists: $destination"
    fi

    log "Migrate unmanaged config: $source -> $destination"
    run mkdir -p "$(dirname "$destination")"
    run mv "$source" "$destination"
}

managed_paths() {
    cat <<'EOF'
.bash_aliases|.bash_aliases
.bash_profile|.bash_profile
.bashrc|.bashrc
.zshenv|.zshenv
.zprofile|.zprofile
.zshrc|.zshrc
.config/shell/path.sh|.config/shell/path.sh
.editorconfig|.editorconfig
.gitconfig_shared|.gitconfig_shared
.vimrc|.vimrc
.claude/keybindings.json|.claude/keybindings.json
.claude/statusline.sh|.claude/statusline.sh
.codex/AGENTS.md|.codex/AGENTS.md
.codex/rules/herdr-git.rules|.codex/rules/herdr-git.rules
.bin/delta-lab|.bin/delta-lab
.bin/git-nlog|.bin/git-nlog
.bin/git-ndiff|.bin/git-ndiff
.bin/herdr-wt|.bin/herdr-wt
.bin/install.sh|.bin/install.sh
.bin/wezterm-sync-windows|.bin/wezterm-sync-windows
.config/nvim|.config/nvim
.config/wezterm|.config/wezterm
.config/herdr/config.toml|.config/herdr/config.toml
.config/herdr-core/config.toml|.config/herdr-core/config.toml
.config/herdr-core/templates|.config/herdr-core/templates
.config/gh/config.yml|.config/gh/config.yml
.config/mise/global.toml|.config/mise/config.toml
.config/starship.toml|.config/starship.toml
EOF
}

config_path_kind() {
    local candidate=$1
    local source
    local destination
    local managed
    local has_child=0

    while IFS='|' read -r source destination; do
        case "$source" in
        .config/*)
            managed="$DOTDIR/$source"
            if [ "$candidate" = "$managed" ]; then
                printf 'exact\n'
                return 0
            fi
            case "$managed" in
            "$candidate"/*) has_child=1 ;;
            esac
            ;;
        esac
    done <<EOF
$(managed_paths)
EOF

    if [ "$has_child" -eq 1 ]; then
        printf 'parent\n'
    else
        printf 'unmanaged\n'
    fi
}

migrate_unmanaged_config_tree() {
    local source=$1
    local entry
    local kind

    kind=$(config_path_kind "$source")
    case "$kind" in
    exact) return 0 ;;
    unmanaged)
        move_config_entry "$source"
        return 0
        ;;
    parent)
        if [ -L "$source" ]; then
            die "managed config parent is a symlink and cannot be migrated safely: $source"
        fi
        [ -d "$source" ] || die "managed config parent is not a directory: $source"
        for entry in "$source"/* "$source"/.[!.]* "$source"/..?*; do
            [ -e "$entry" ] || [ -L "$entry" ] || continue
            migrate_unmanaged_config_tree "$entry"
        done
        ;;
    esac
}

migrate_legacy_config() {
    local destination="$HOME/.config"
    local entry

    if [ -L "$destination" ]; then
        link_points_to "$destination" "$DOTDIR/.config" ||
            die "$destination is a symlink not owned by this repository"
        LEGACY_CONFIG=1
        log "Migrate legacy whole-directory link: $destination"
        run rm "$destination"
        run mkdir -p "$destination"

        for entry in \
            "$DOTDIR/.config"/* \
            "$DOTDIR/.config"/.[!.]* \
            "$DOTDIR/.config"/..?*; do
            [ -e "$entry" ] || [ -L "$entry" ] || continue
            migrate_unmanaged_config_tree "$entry"
        done
    elif [ -e "$destination" ] && [ ! -d "$destination" ]; then
        die "$destination exists but is not a directory"
    else
        run mkdir -p "$destination"
    fi
}

migrate_legacy_bin() {
    local destination="$HOME/.bin"

    if [ -L "$destination" ]; then
        link_points_to "$destination" "$DOTDIR/.bin" ||
            die "$destination is a symlink not owned by this repository"
        LEGACY_BIN=1
        log "Migrate legacy whole-directory link: $destination"
        backup_to "$DOTDIR/.bin/todome" ".bin/todome"
        run rm "$destination"
        run mkdir -p "$destination"
    elif [ -e "$destination" ] && [ ! -d "$destination" ]; then
        die "$destination exists but is not a directory"
    else
        backup_to "$DOTDIR/.bin/todome" ".bin/todome"
        run mkdir -p "$destination"
    fi
}

remove_legacy_link() {
    local destination=$1
    local source=$2

    if link_points_to "$destination" "$source"; then
        log "Remove obsolete link: $destination"
        run rm "$destination"
    fi
}

remove_git_section() {
    local section=$1

    if git config --file "$HOME/.gitconfig" --get-regexp "^${section}\\." \
        >/dev/null 2>&1; then
        run git config --file "$HOME/.gitconfig" --remove-section "$section"
    fi
}

ensure_git_include() {
    local include_path='~/.gitconfig_shared'

    if [ "$DRY_RUN" -eq 1 ] && link_points_to "$HOME/.gitconfig" "$DOTDIR/.gitconfig"; then
        log "Migrate personal Git config out of the repository"
        print_command rm "$HOME/.gitconfig"
        print_command mv "$DOTDIR/.gitconfig" "$HOME/.gitconfig"
        print_command git config --file "$HOME/.gitconfig" --remove-section init
        print_command git config --file "$HOME/.gitconfig" --remove-section pager
        print_command git config --file "$HOME/.gitconfig" --add include.path "$include_path"
        return 0
    fi

    if link_points_to "$HOME/.gitconfig" "$DOTDIR/.gitconfig"; then
        log "Migrate personal Git config out of the repository"
        run rm "$HOME/.gitconfig"
        run mv "$DOTDIR/.gitconfig" "$HOME/.gitconfig"
        remove_git_section init
        remove_git_section pager
    elif [ -L "$HOME/.gitconfig" ]; then
        die "$HOME/.gitconfig is a symlink not owned by this repository"
    fi

    run mkdir -p "$HOME"
    if [ ! -e "$HOME/.gitconfig" ]; then
        run touch "$HOME/.gitconfig"
    fi

    if ! git config --file "$HOME/.gitconfig" --get-all include.path 2>/dev/null |
        grep -Fqx "$include_path"; then
        log "Add shared Git config include"
        run git config --file "$HOME/.gitconfig" --add include.path "$include_path"
    fi
}

# zdiff3 keeps the common ancestor in conflict markers, which delta compares
# against both sides. Older Git rejects the value, so it cannot go into
# .gitconfig_shared. A style the user already chose is kept.
configure_git_conflict_style() {
    local help

    help=$(git merge-file -h 2>&1 || true)
    case "$help" in
    *zdiff3*) ;;
    *) return 0 ;;
    esac
    git config --file "$HOME/.gitconfig" --get merge.conflictStyle \
        >/dev/null 2>&1 && return 0

    log "Set the Git conflict style to zdiff3"
    run git config --file "$HOME/.gitconfig" merge.conflictStyle zdiff3
}

install_managed_paths() {
    local source
    local destination

    while IFS='|' read -r source destination; do
        [ -n "$source" ] || continue
        link_path "$DOTDIR/$source" "$HOME/$destination"
    done < <(managed_paths)
}

install_fonts() {
    local font_dir
    local font

    case "$OS" in
    Linux) font_dir="$HOME/.local/share/fonts" ;;
    Darwin) font_dir="$HOME/Library/Fonts" ;;
    esac

    run mkdir -p "$font_dir"
    while IFS= read -r font; do
        link_path "$font" "$font_dir/$(basename "$font")"
    done < <(
        find "$DOTDIR/fonts" -type f \( -name '*.ttf' -o -name '*.otf' \) -print |
            sort
    )

    if [ "$OS" = Linux ] && command -v fc-cache >/dev/null 2>&1; then
        log "Refresh font cache"
        run fc-cache -f "$font_dir"
    fi
}

install_vim_plug() {
    local plug_path="$HOME/.vim/autoload/plug.vim"

    if [ -f "$plug_path" ]; then
        log "vim-plug is already installed"
        return 0
    fi

    log "Install vim-plug: $plug_path"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command curl -fLo "$plug_path" --create-dirs \
            https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
    else
        curl -fLo "$plug_path" --create-dirs \
            https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
    -n | --dry-run) DRY_RUN=1 ;;
    -d | --debug) DEBUG=1 ;;
    --skip-tools) INSTALL_TOOLS=0 ;;
    --with-herdr-core) INSTALL_HERDR_CORE=1 ;;
    --with-herdr-app) INSTALL_HERDR_APP=1 ;;
    --with-wsl-mtu) INSTALL_WSL_MTU=1 ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        die "unknown option: $1"
        ;;
    esac
    shift
done

if [ "$DEBUG" -eq 1 ]; then
    set -x
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
DOTDIR=$(cd "$SCRIPT_DIR/.." && pwd -P)
OS=$(uname -s)

case "$OS" in
Linux | Darwin) ;;
*) die "unsupported operating system: $OS" ;;
esac

[ "$DOTDIR" != "$HOME" ] ||
    die "the dotfiles repository must not be the home directory"

# Tool installers live in separate files; tools.sh holds their shared helpers.
for module in tools nix mise gh jq vite-plus cf claude codex antigravity herdr-core herdr-app skills wsl-mtu; do
    [ -f "$DOTDIR/.bin/install.d/$module.sh" ] ||
        die "installer module not found: $DOTDIR/.bin/install.d/$module.sh"
    . "$DOTDIR/.bin/install.d/$module.sh"
done
unset module
. "$DOTDIR/.bin/install.d/wsl.sh"

log "Dotfiles source: $DOTDIR"
log "Target home: $HOME"
[ "$DRY_RUN" -eq 0 ] || log "Dry-run mode: no files will be changed"

migrate_legacy_config
migrate_legacy_bin
remove_legacy_link "$HOME/.gitignore" "$DOTDIR/.gitignore"
remove_legacy_link "$HOME/.tmux.conf" "$DOTDIR/.tmux.conf"
remove_legacy_link "$HOME/.bin/nvim-versions.tsv" "$DOTDIR/.bin/nvim-versions.tsv"
ensure_git_include
configure_git_conflict_style
warn_mise_gh_helper
check_claude_config_dir
install_managed_paths
install_fonts
# Use the repository copy as the installed link does not exist in dry-run mode.
. "$DOTDIR/.config/shell/path.sh"
install_vim_plug
if [ "$INSTALL_TOOLS" -eq 1 ]; then
    install_nix
    install_nix_profile
    install_mise_tools
    install_vite_plus
    install_cf
    install_claude_code
    install_codex
    install_antigravity
    [ "$INSTALL_HERDR_CORE" -eq 0 ] || install_herdr_core
    [ "$INSTALL_HERDR_APP" -eq 0 ] || install_herdr_app
    install_agent_skills
else
    log "Skip tool installation: Nix and its profile, mise tools, Vite+, cf, Claude Code, Codex, Antigravity CLI, agent skills"
    [ "$INSTALL_HERDR_CORE" -eq 0 ] || log "Skip herdr-core installation: --skip-tools takes precedence"
fi
configure_claude_code
configure_codex_profile
[ "$INSTALL_HERDR_APP" -eq 0 ] || configure_herdr_app
[ "$INSTALL_WSL_MTU" -eq 0 ] || install_wsl_mtu
print_wsl_voice_setup

if [ -n "$BACKUP_DIR" ]; then
    log "Backup: $BACKUP_DIR"
fi
log "Dotfiles installation completed"
[ "$INSTALL_TOOLS" -eq 0 ] || print_gh_next_steps
log "Open a new terminal, or source ~/.config/shell/path.sh to update PATH in this shell"
if is_wsl; then
    log 'Copy WezTerm settings to Windows from WSL: ~/.bin/wezterm-sync-windows'
fi
