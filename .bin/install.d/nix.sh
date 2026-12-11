# Bootstrap Nix without touching the managed user shell files.
install_nix() {
    tool_is_available nix && return 0

    if [ "$OS" = Linux ] && [ ! -d "${DOTFILES_SYSTEMD_RUNTIME_DIR:-/run/systemd/system}" ]; then
        run_official_installer nix https://nixos.org/nix/install \
            NIX_INSTALLER_NO_MODIFY_PROFILE=1 NIX_INSTALLER_NO_CHANNEL_ADD=1 \
            -- sh --no-daemon
    elif [ "$OS" = Darwin ] && [ "$(uname -m)" = x86_64 ]; then
        # Nix 2.36 dropped Intel Mac builds. The 2.35 daemon installer can
        # edit system-wide shell profiles, but does not edit user dotfiles.
        run_official_installer nix https://releases.nixos.org/nix/nix-2.35.2/install \
            -- sh --daemon --yes --no-channel-add
    else
        run_official_installer nix https://channels.nixos.org/nix-latest/nix-installer \
            -- sh install --no-confirm --no-modify-profile
    fi

    [ "$DRY_RUN" -eq 0 ] || return 0
    . "$DOTDIR/.config/shell/path.sh"
    tool_is_available nix || die "Nix was installed but is not on PATH"
}

install_nix_profile() {
    local staged
    local package
    local profile_tree
    local nix_path nix_version
    local profile_add=add
    local nix_env=nix-env
    local -a nix_command=(nix --extra-experimental-features 'nix-command flakes')

    if nix_path=$(command -v nix); then
        # Nix 2.30 renamed this command. Select it before the build so a
        # failed add on newer Nix never retries the operation as install.
        nix_version=$("$nix_path" --version)
        nix_version=${nix_version##* }
        if [[ $nix_version =~ ^([0-9]+)\.([0-9]+) ]] &&
            [ "${BASH_REMATCH[1]}" = 2 ] && [ "${BASH_REMATCH[2]}" -lt 30 ]; then
            profile_add=install
        fi
        nix_env="$(dirname "$nix_path")/nix-env"
        if [ ! -x "$nix_env" ]; then
            nix_env=$(command -v nix-env || true)
        fi
    fi

    log "Apply the locked dotfiles Nix profile: $DOTFILES_NIX_PROFILE"
    if [ "$DRY_RUN" -eq 1 ]; then
        print_command "${nix_command[@]}" \
            build --no-update-lock-file 'path:<temporary>/flake#dotfiles' --out-link '<temporary>/result'
        print_command "${nix_command[@]}" \
            profile "$profile_add" --profile '<temporary>/profile' '<dotfiles store path>'
        print_command "${nix_env:-nix-env}" --profile "$DOTFILES_NIX_PROFILE" --set '<profile store path>'
        return 0
    fi
    [ -n "$nix_env" ] || die "nix-env is needed to activate the dotfiles Nix profile"

    TOOL_STAGING_DIR=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-nix-profile.XXXXXX")
    staged=$TOOL_STAGING_DIR
    trap cleanup_tool_staging EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # A path flake is copied into the store. Include only the two manifests.
    mkdir -p "$staged/flake" "$(dirname "$DOTFILES_NIX_PROFILE")"
    cp "$DOTDIR/flake.nix" "$DOTDIR/flake.lock" "$staged/flake/"
    run_tool_command "${nix_command[@]}" \
        build --no-update-lock-file "path:$staged/flake#dotfiles" --out-link "$staged/result"
    package=$(readlink "$staged/result")
    run_tool_command "${nix_command[@]}" profile "$profile_add" --profile "$staged/profile" "$package"
    # Activate the complete, already registered profile with one Nix
    # generation switch. Failed builds leave the current generation usable.
    profile_tree=$(readlink "$staged/profile-1-link")
    run_tool_command "$nix_env" --profile "$DOTFILES_NIX_PROFILE" --set "$profile_tree"

    cleanup_tool_staging
    trap - EXIT HUP INT TERM
    . "$DOTDIR/.config/shell/path.sh"
}
