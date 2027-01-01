#!/usr/bin/env bash
set -euo pipefail
DOTDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-install-test.XXXXXX")
cleanup_tests() {
    local status=$?
    if [ "$status" -ne 0 ] && [ -n "${OUTPUT:-}" ] && [ -f "$OUTPUT" ]; then
        cat "$OUTPUT" >&2
    fi
    rm -rf "$TEST_ROOT"
}
trap cleanup_tests EXIT
trap 'exit 1' HUP INT TERM
CASE_NUMBER=0

# Keep every tool's files under the test HOME. GitHub's Ubuntu runners set
# XDG_CONFIG_HOME, which would make the installer look for gh's hosts.yml
# outside the test HOME.
unset XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME NIX_STATE_HOME \
    GH_CONFIG_DIR MISE_DATA_DIR MISE_SHIMS_DIR PNPM_HOME ZDOTDIR GOBIN GOPATH
# Copy a real fixture instead of a mise shim that depends on its original HOME.
TEST_JQ=
while IFS= read -r candidate; do
    case "$(readlink "$candidate" 2>/dev/null || true)" in
        mise | */mise) continue ;;
    esac
    TEST_JQ=$candidate
    break
done < <(type -aP jq || true)
unset candidate
if [ -z "$TEST_JQ" ]; then
    printf 'error: tests/install.sh requires jq on PATH (a mise shim is not sufficient)\n' >&2
    exit 1
fi
export TEST_JQ

# System commands for the installer under test, without the tools it manages.
# CI images ship some of them (for example /usr/bin/gh on GitHub's Ubuntu
# runners), which would otherwise be reused instead of exercising the install.
SYSTEM_BIN="$TEST_ROOT/system-bin"
mkdir -p "$SYSTEM_BIN"
for system_dir in /usr/bin /bin /usr/sbin /sbin; do
    [ -d "$system_dir" ] || continue
    for system_command in "$system_dir"/*; do
        name=${system_command##*/}
        case "$name" in hc | herdr-app | herdr-app.exe | gh | go | jq | nix | nix-env | mise | claude | codex | agy | nvim | starship | vp | node | npx | cf | pnpm) continue ;; esac
        [ -x "$system_command" ] && [ ! -e "$SYSTEM_BIN/$name" ] || continue
        ln -s "$system_command" "$SYSTEM_BIN/$name"
    done
done
unset system_dir system_command name

fail() {
    printf 'not ok - %s\n' "$*" >&2
    exit 1
}
assert_file() { [ -f "$1" ] || fail "expected file: $1"; }
assert_contains() { grep -F -e "$2" "$1" >/dev/null || fail "expected '$2' in $1"; }

setup_case() {
    CASE_NUMBER=$((CASE_NUMBER + 1))
    CASE_ROOT="$TEST_ROOT/case-$CASE_NUMBER"
    REPO="$CASE_ROOT/repo"
    HOME_DIR="$CASE_ROOT/home"
    MOCK_BIN="$CASE_ROOT/mock-bin"
    OUTPUT="$CASE_ROOT/output"
    mkdir -p "$REPO/.bin" "$REPO/.config" "$REPO/.codex/rules" \
        "$REPO/.vim" "$REPO/fonts" "$HOME_DIR/.vim/autoload" "$MOCK_BIN"
    cp "$DOTDIR/.bin/install.sh" "$REPO/.bin/install.sh"
    cp "$DOTDIR/.bin/herdr-wt" "$REPO/.bin/herdr-wt"
    cp "$DOTDIR/.bin/delta-lab" "$REPO/.bin/delta-lab"
    cp "$DOTDIR/.bin/wezterm-sync-windows" "$REPO/.bin/wezterm-sync-windows"
    cp "$DOTDIR/flake.nix" "$DOTDIR/flake.lock" "$REPO/"
    cp -R "$DOTDIR/.bin/install.d" "$REPO/.bin/install.d"
    cp -R "$DOTDIR/system" "$REPO/system"
    mkdir -p "$CASE_ROOT/tmp"
    mkdir -p "$REPO/.config/shell" "$REPO/.config/nvim" "$REPO/.config/wezterm" \
        "$REPO/.config/herdr" "$REPO/.config/herdr-core/templates" \
        "$REPO/.config/herdr-app" "$REPO/.config/gh" "$REPO/.config/mise"
    cp "$DOTDIR/.config/herdr-app/settings.json" "$REPO/.config/herdr-app/settings.json"
    cp "$DOTDIR/.config/mise/global.toml" "$REPO/.config/mise/global.toml"
    cat > "$REPO/.config/shell/path.sh" <<'EOF'
PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
DOTFILES_NIX_PROFILE="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles"
PATH="$DOTFILES_NIX_PROFILE/bin:$HOME/.local/share/mise/shims:$HOME/.local/bin:$HOME/.bin:$PNPM_HOME/bin:$PNPM_HOME:$HOME/.nix-profile/bin:${TEST_BIN}:${TEST_SYSTEM_BIN}"
export PATH PNPM_HOME
EOF
    : > "$REPO/.config/nvim/init.lua"
    : > "$REPO/.config/wezterm/wezterm.lua"
    : > "$REPO/.config/herdr/config.toml"
    : > "$REPO/.config/herdr-core/config.toml"
    : > "$REPO/.config/herdr-core/templates/reviewer.md"
    : > "$REPO/.config/gh/config.yml"
    cp "$DOTDIR/.config/starship.toml" "$REPO/.config/starship.toml"
    cp "$DOTDIR/.zshenv" "$REPO/.zshenv"
    cp "$DOTDIR/agent-skills.json" "$REPO/agent-skills.json"
    for source in .bash_aliases .bash_profile .bashrc .zprofile .zshrc \
        .editorconfig .gitconfig_shared .vimrc .codex/AGENTS.md \
        .codex/rules/herdr-git.rules .bin/git-nlog .bin/git-ndiff; do
        mkdir -p "$REPO/$(dirname "$source")"
        : > "$REPO/$source"
    done
    cp "$DOTDIR/.codex/AGENTS.md" "$REPO/.codex/AGENTS.md"
    cp "$DOTDIR/.codex/dotfiles.config.toml" "$REPO/.codex/dotfiles.config.toml"
    cp -R "$DOTDIR/.claude" "$REPO/.claude"
    : > "$REPO/fonts/test.ttf"
    : > "$HOME_DIR/.vim/autoload/plug.vim"
    chmod +x "$REPO/.bin/install.sh"
    cat > "$MOCK_BIN/uname" <<'EOF'
#!/bin/sh
case "$1" in
    -s) printf '%s\n' "${TEST_OS:-Linux}" ;;
    -m) printf '%s\n' "${TEST_ARCH:-x86_64}" ;;
    -r) printf '%s\n' "${TEST_KERNEL:-generic}" ;;
    *) printf '%s\n' "${TEST_OS:-Linux}" ;;
esac
EOF
    chmod +x "$MOCK_BIN/uname"
    write_mock_curl
    write_fake_nix
    write_fake_mise
    write_fake_npx
    export TEST_BIN="$MOCK_BIN" TEST_OS=Linux TEST_ARCH=x86_64
    export DOTFILES_SYSTEMD_RUNTIME_DIR="$CASE_ROOT/systemd/system"
}

# Offline stand-in for the official tool installers. The fake installer records
# its arguments and selected environment, then creates a runnable command.
write_mock_curl() {
    cat > "$MOCK_BIN/curl" <<'EOF'
#!/bin/sh
output= url=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) output=$2; shift ;;
        --retry | --connect-timeout | --max-time) shift ;;
        -*) ;;
        *) url=$1 ;;
    esac
    shift
done
printf '%s\n' "$url" >> "$HOME/curl.log"
[ -z "${FAKE_CURL_FAIL:-}" ] || exit 22
case "$url" in
    https://nixos.org/nix/install | https://channels.nixos.org/nix-latest/nix-installer | https://releases.nixos.org/nix/nix-2.35.2/install)
        tool=nix ;;
    https://claude.ai/install.sh) tool=claude ;;
    https://chatgpt.com/codex/install.sh) tool=codex ;;
    https://antigravity.google/cli/install.sh) tool=antigravity ;;
    https://vite.plus) tool=vite-plus ;;
    https://releases.herdr.dev/core/install.sh) tool=herdr-core ;;
    https://releases.herdr.dev/app/install.sh) tool=herdr-app ;;
    *) exit 22 ;;
esac
if [ "$tool" = nix ]; then
    cat > "$output" <<'SCRIPT'
#!/bin/sh
printf 'nix args=%s nomodify=%s nochannel=%s\n' "$*" \
    "${NIX_INSTALLER_NO_MODIFY_PROFILE:-}" "${NIX_INSTALLER_NO_CHANNEL_ADD:-}" >> "$HOME/installers.log"
[ -z "${FAKE_INSTALLER_SLEEP:-}" ] || exec sleep "$FAKE_INSTALLER_SLEEP"
[ -z "${FAKE_INSTALLER_FAIL:-}" ] || exit 3
[ -z "${FAKE_INSTALLER_NO_BIN:-}" ] || exit 0
mkdir -p "$HOME/.nix-profile/bin"
cp "$TEST_BIN/fake-nix" "$HOME/.nix-profile/bin/nix"
if [ -z "${FAKE_SPLIT_NIX_ENV:-}" ]; then
    cp "$TEST_BIN/fake-nix-env" "$HOME/.nix-profile/bin/nix-env"
else
    cp "$TEST_BIN/fake-nix-env" "$TEST_BIN/nix-env"
fi
SCRIPT
    exit 0
fi
if [ "$tool" = vite-plus ]; then
    cat > "$output" <<'SCRIPT'
#!/bin/sh
printf 'vite-plus ci=%s node=%s pm=%s nomodify=%s vp_home=%s\n' "${CI:-}" \
    "${VP_NODE_MANAGER:-}" "${VP_PM_MANAGER:-}" "${VP_SELF_SETUP_NO_MODIFY_PATH:-}" \
    "${VP_HOME:-}" >> "$HOME/installers.log"
mkdir -p "$HOME/.local/share/vite-plus/bin"
printf '#!/bin/sh\necho vp\n' > "$HOME/.local/share/vite-plus/bin/vp"
chmod +x "$HOME/.local/share/vite-plus/bin/vp"
SCRIPT
    exit 0
fi
if [ "$tool" = herdr-core ]; then
    # Like the official script: herdr-core in HC_INSTALL_DIR, hc linked beside it.
    cat > "$output" <<'SCRIPT'
#!/bin/sh
printf 'herdr-core dir=%s version=%s\n' "${HC_INSTALL_DIR:-}" "${HC_VERSION:-}" >> "$HOME/installers.log"
bin=${HC_INSTALL_DIR:-$HOME/.local/bin}
mkdir -p "$bin"
printf '#!/bin/sh\necho hc 0.0.0\n' > "$bin/herdr-core"
chmod +x "$bin/herdr-core"
[ -e "$bin/hc" ] || ln -s herdr-core "$bin/hc"
SCRIPT
    exit 0
fi
if [ "$tool" = antigravity ]; then
    # Like the official script: install into --dir, then edit shell profiles
    # found through the environment. The log keeps the caller's HOME.
    cat > "$output" <<SCRIPT
#!/bin/sh
printf 'antigravity args=%s home=%s\\n' "\$*" "\$HOME" >> "$HOME/installers.log"
mkdir -p "\$2" "\$HOME" "\$ZDOTDIR" "\$XDG_CONFIG_HOME/fish"
echo 'agy profile edit' >> "\$HOME/.bashrc"
echo 'agy profile edit' >> "\$ZDOTDIR/.zshrc"
echo 'agy profile edit' >> "\$XDG_CONFIG_HOME/fish/config.fish"
printf '#!/bin/sh\\necho agy\\n' > "\$2/agy"
chmod +x "\$2/agy"
SCRIPT
    exit 0
fi
cat > "$output" <<SCRIPT
#!/bin/sh
printf '$tool args=%s noninteractive=%s dir=%s\\n' "\$*" \\
    "\${CODEX_NON_INTERACTIVE:-}" "\${CODEX_INSTALL_DIR:-}" \\
    >> "\$HOME/installers.log"
[ -z "\${FAKE_INSTALLER_SLEEP:-}" ] || exec sleep "\$FAKE_INSTALLER_SLEEP"
[ -z "\${FAKE_INSTALLER_FAIL:-}" ] || exit 3
[ -z "\${FAKE_INSTALLER_NO_BIN:-}" ] || exit 0
mkdir -p "\$HOME/.local/bin"
printf '#!/bin/sh\\necho $tool\\n' > "\$HOME/.local/bin/$tool"
chmod +x "\$HOME/.local/bin/$tool"
SCRIPT
EOF
    chmod +x "$MOCK_BIN/curl"
}

# Offline stand-ins for Nix commands and the profile's tools.
write_fake_nix() {
    cat > "$MOCK_BIN/fake-nix" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then printf 'nix (Nix) %s\n' "${FAKE_NIX_VERSION:-2.35.2}"; exit 0; fi
[ "$1" = --extra-experimental-features ] && [ "$2" = 'nix-command flakes' ] || exit 7
shift 2
case "$1" in
    build)
        [ "$2" = --no-update-lock-file ] && [ "$4" = --out-link ] || exit 7
        flake_dir=${3#path:}
        flake_dir=${flake_dir%#dotfiles}
        [ -s "$flake_dir/flake.nix" ] && [ -s "$flake_dir/flake.lock" ]
        printf '%s\n' "$$" > "$HOME/nix-build.pid"
        [ -z "${FAKE_NIX_BUILD_SLEEP:-}" ] || exec sleep "$FAKE_NIX_BUILD_SLEEP"
        [ -z "${FAKE_NIX_BUILD_FAIL:-}" ] || { echo 'mock Nix build failed' >&2; exit 8; }
        output="$HOME/fake-store/dotfiles-${FAKE_PROFILE_VERSION:-1}"
        mkdir -p "$output/bin"
        rm -f "$output/bin/jq"
        cp "$TEST_JQ" "$output/bin/jq"
        cp "$TEST_BIN/fake-mise" "$output/bin/mise"
        for tool in gh nvim; do
            printf '#!/bin/sh\necho %s\n' "$tool" > "$output/bin/$tool"
            chmod +x "$output/bin/$tool"
        done
        ln -s "$output" "$5"
        ;;
    profile)
        [ "$2" = "${FAKE_NIX_PROFILE_COMMAND:-add}" ] && [ "$3" = --profile ] && [ -d "$5/bin" ] || exit 7
        printf '%s\n' "$2" >> "$HOME/nix-profile-command.log"
        ln -s "$5" "$4-1-link"
        ln -s "$(basename "$4")-1-link" "$4"
        ;;
    *) exit 7 ;;
esac
EOF
    cat > "$MOCK_BIN/fake-nix-env" <<'EOF'
#!/bin/sh
set -eu
[ "$1" = --profile ] && [ "$3" = --set ] && [ -d "$4/bin" ] || exit 7
if [ "$(readlink "$2" || true)" != "$4" ]; then
    printf '%s\n' "$4" >> "$HOME/profile.log"
    ln -sfn "$4" "$2"
fi
EOF
    chmod +x "$MOCK_BIN/"fake-{nix,nix-env}
}

write_fake_mise() {
    cat > "$MOCK_BIN/fake-mise" <<'EOF'
#!/bin/sh
set -eu
bin="$HOME/mise-bin"
shims="$HOME/.local/share/mise/shims"
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles/bin"
case "${0##*/}" in
    mise) ;;
    *) exec "$bin/${0##*/}" "$@" ;;
esac
case "${1:-}" in
    --version) echo mise; exit ;;
    activate)
        printf '%s\n' "$2" >> "$HOME/mise-activate.log"
        printf 'export PATH="%s:%s:%s"\n' "${PATH%%:"$shims":*}" "$bin" "${PATH#*:"$shims":}"
        exit ;;
esac
[ "$1" = -C ] && [ "$2" = "$HOME" ] || exit 7
shift 2
printf '%s\n' "$*" >> "$HOME/mise.log"
case "$1" in
    install)
        [ -f "$HOME/.config/mise/config.toml" ] && [ "$(command -v mise)" = "$profile/mise" ]
        [ -z "${FAKE_MISE_FAIL:-}" ] || exit 8
        mkdir -p "$bin"
        cp "$TEST_BIN/fake-pnpm" "$bin/pnpm"
        cp "$TEST_BIN/fake-npx" "$bin/npx"
        for tool in node npm go marp; do
            printf '#!/bin/sh\necho %s\n' "$tool" > "$bin/$tool"
            chmod +x "$bin/$tool"
        done
        ;;
    reshim)
        mkdir -p "$shims"
        for tool in node npm npx go pnpm marp; do
            ln -sf "$profile/mise" "$shims/$tool"
        done
        ;;
    exec)
        shift
        [ "$1" = -- ]
        shift
        [ "$1" != pnpm ] || [ "$MISE_ACTIVATE_AGGRESSIVE" = 1 ]
        PATH="$bin:$PATH" exec "$@"
        ;;
    *) exit 7 ;;
esac
EOF
    cat > "$MOCK_BIN/fake-pnpm" <<'EOF'
#!/bin/sh
set -eu
if [ "${1:-}" = --version ]; then echo pnpm; exit; fi
[ "$(command -v node)" = "$HOME/mise-bin/node" ] || exit 7
[ "$#" -eq 6 ] && [ "$1" = "--config.global-bin-dir=$PNPM_HOME/bin" ] &&
    [ "$2 $3 $4 $5 $6" = '--config.engine-strict=true --config.minimum-release-age-exclude=cf add --global cf@latest' ] || exit 7
if read -r input; then exit 7; fi
printf '%s\n' "$*" >> "$HOME/pnpm.log"
[ -z "${FAKE_PNPM_FAIL:-}" ] || exit 8
mkdir -p "$PNPM_HOME/bin"
cat > "$PNPM_HOME/bin/cf" <<SCRIPT
#!/bin/sh
[ "\$(node --version)" = node ] || exit 7
echo ${FAKE_CF_LATEST:-1.0.0}
SCRIPT
chmod +x "$PNPM_HOME/bin/cf"
EOF
    chmod +x "$MOCK_BIN/"fake-{mise,pnpm}
}

# Offline stand-in for npx running the skills CLI. It records each call and
# fails for the source named in FAKE_NPX_FAIL_SOURCE.
write_fake_npx() {
    cat > "$MOCK_BIN/fake-npx" <<'EOF'
#!/bin/sh
[ "${1:-}" != --version ] || { echo 10.0.0; exit 0; }
printf '%s\n' "$*" >> "$HOME/npx.log"
case " $* " in *" ${FAKE_NPX_FAIL_SOURCE:-no-such-source} "*) exit 1 ;; esac
EOF
    chmod +x "$MOCK_BIN/fake-npx"
}

run_installer() {
    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" \
        TEST_BIN="$MOCK_BIN" TEST_SYSTEM_BIN="$SYSTEM_BIN" TEST_OS="$TEST_OS" TEST_ARCH="$TEST_ARCH" \
        TMPDIR="$CASE_ROOT/tmp" \
        "$REPO/.bin/install.sh" "$@" > "$OUTPUT" 2>&1
}
expect_failure() { if run_installer "$@"; then fail "expected installer failure: $*"; fi; }
test_git_pager() {
    local root="$TEST_ROOT/git-pager" key pager
    mkdir -p "$root/bin"
    printf '#!/bin/sh\necho "delta $*"\n' >"$root/bin/delta"
    printf '#!/bin/sh\necho less\n' >"$root/bin/less"
    chmod +x "$root/bin/delta" "$root/bin/less"
    for key in log show diff grep; do
        pager=$(git config --file "$DOTDIR/.gitconfig_shared" "pager.$key")
        [ "$(PATH="$root/bin" /bin/sh -c "$pager")" = 'delta ' ] ||
            fail "pager.$key does not use delta"
        mv "$root/bin/delta" "$root/delta"
        [ "$(PATH="$root/bin" /bin/sh -c "$pager")" = less ] ||
            fail "pager.$key has no fallback without delta"
        mv "$root/delta" "$root/bin/delta"
    done
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.features)" = diff-highlight ] ||
        fail 'delta does not default to the diff-highlight look'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.keep-plus-minus-markers)" = true ] ||
        fail 'delta does not keep the diff markers'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.word-diff-regex)" = '[a-zA-Z0-9_]+|\S' ] ||
        fail 'delta does not compare Japanese text by character'
    pager=$(git config --file "$DOTDIR/.gitconfig_shared" interactive.diffFilter)
    [ "$(PATH="$root/bin" /bin/sh -c "$pager")" = 'delta --color-only' ] ||
        fail 'interactive.diffFilter does not use delta'
    rm "$root/bin/delta"
    ln -s "$(command -v cat)" "$root/bin/cat"
    [ "$(echo unchanged | PATH="$root/bin" /bin/sh -c "$pager")" = unchanged ] ||
        fail 'interactive.diffFilter has no fallback without delta'
    printf 'ok - Git pager uses delta and falls back to less\n'
}

test_delta_lab() {
    local root="$TEST_ROOT/delta-lab" lab
    mkdir -p "$root/bin" "$root/home/.bin"
    lab="$root/lab dir"
    printf '#!/bin/sh\ncat\n' >"$root/bin/delta"
    chmod +x "$root/bin/delta"
    ln -s "$DOTDIR/.bin/delta-lab" "$root/home/.bin/delta-lab"
    printf '[user]\n\tname = real\n' >"$root/home/.gitconfig"
    run_lab() {
        HOME="$root/home" PATH="$root/bin:$SYSTEM_BIN" DELTA_LAB_DIR="$lab" \
            DELTA_FEATURES=from-caller "$root/home/.bin/delta-lab" "$@"
    }

    run_lab setup >"$root/out"
    assert_contains "$lab/home/.gitconfig" "$DOTDIR/.gitconfig_shared"
    git -C "$lab/sample" diff --quiet && fail 'the sample has no unstaged change'
    [ "$(git -C "$lab/conflict" diff --name-only --diff-filter=U)" = app.py ] ||
        fail 'the conflict sample has no conflict'
    grep -q '^|||||||' "$lab/conflict/app.py" || fail 'the conflict has no common ancestor'
    local show_features='alias.features=!echo "features=${DELTA_FEATURES-unset}"'
    run_lab run default -c "$show_features" features >"$root/out"
    assert_contains "$root/out" 'features=unset'
    run_lab run some-preset -c "$show_features" features >"$root/out"
    assert_contains "$root/out" 'features=some-preset'
    [ "$(cat "$root/home/.gitconfig")" = "$(printf '[user]\n\tname = real')" ] ||
        fail 'delta-lab changed the real Git config'

    GIT_INDEX_FILE="$root/caller-index" run_lab setup >"$root/out"
    [ ! -e "$root/caller-index" ] || fail 'delta-lab wrote to the caller index'

    rm "$lab/.delta-lab"
    if run_lab setup >"$root/out" 2>&1; then fail 'delta-lab replaced a foreign directory'; fi
    [ -d "$lab/sample" ] || fail 'delta-lab deleted a foreign directory'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.lab-lines.line-numbers)" = 'true' ] ||
        fail 'unexpected delta.lab-lines.line-numbers'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.lab-split.side-by-side)" = 'true' ] ||
        fail 'unexpected delta.lab-split.side-by-side'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.lab-grep.grep-output-type)" = 'ripgrep' ] ||
        fail 'unexpected delta.lab-grep.grep-output-type'
    [ "$(git config --file "$DOTDIR/.gitconfig_shared" delta.lab-nav.navigate)" = 'true' ] ||
        fail 'unexpected delta.lab-nav.navigate'
    printf 'ok - delta-lab builds isolated samples\n'
}

test_git_conflict_style() {
    local real_git
    real_git=$(command -v git)

    setup_case
    # Stand in for a Git that supports zdiff3, and then for one that does not.
    cat > "$MOCK_BIN/git" <<EOF
#!/bin/sh
if [ "\$1 \${2:-}" = 'merge-file -h' ]; then
    echo "\${FAKE_MERGE_FILE_HELP---zdiff3}"
    exit 129
fi
exec "$real_git" "\$@"
EOF
    chmod +x "$MOCK_BIN/git"
    run_installer --skip-tools
    [ "$("$real_git" config --file "$HOME_DIR/.gitconfig" merge.conflictStyle)" = zdiff3 ] ||
        fail 'zdiff3 was not set'

    "$real_git" config --file "$HOME_DIR/.gitconfig" merge.conflictStyle merge
    run_installer --skip-tools
    [ "$("$real_git" config --file "$HOME_DIR/.gitconfig" merge.conflictStyle)" = merge ] ||
        fail 'the chosen conflict style was replaced'

    "$real_git" config --file "$HOME_DIR/.gitconfig" --unset merge.conflictStyle
    FAKE_MERGE_FILE_HELP=--diff3 run_installer --skip-tools
    if "$real_git" config --file "$HOME_DIR/.gitconfig" merge.conflictStyle >/dev/null; then
        fail 'zdiff3 was set for a Git without it'
    fi
    printf 'ok - zdiff3 is set only where Git supports it\n'
}

test_path_sh() {
    local root="$TEST_ROOT/path-sh"
    local home="$root/home"
    local brew="$root/brew"
    local gnubin="$brew/opt/make/libexec/gnubin"
    local shell actual expected

    mkdir -p "$home/.docker/bin" "$brew/bin" "$brew/sbin" "$gnubin"
    printf '#!/bin/sh\n' > "$brew/bin/brew"
    chmod +x "$brew/bin/brew"

    for shell in sh bash zsh; do
        command -v "$shell" >/dev/null 2>&1 || continue
        # Start with Homebrew at the end, as macOS path_helper can leave it, and
        # source twice to check that nothing is duplicated.
        actual=$(HOME="$home" HOMEBREW_PREFIX="$brew" PATH="/usr/bin:/bin:$brew/bin:$home/.local/share/mise/shims" \
            "$(command -v "$shell")" -c 'set -u; . "$1"; . "$1"; printf "%s\n" "$PATH"' \
            "$shell" "$DOTDIR/.config/shell/path.sh")
        expected="$home/.local/state/nix/profiles/dotfiles/bin:$home/.local/share/mise/shims:$home/.local/bin:$home/.bin:$home/.local/share/pnpm/bin:$home/.local/share/pnpm:$gnubin:$brew/bin:$brew/sbin"
        case "$actual" in
        "$expected:"*) ;;
        *) fail "$shell: unexpected PATH order: $actual" ;;
        esac
        case "$actual" in
        *":/usr/bin:/bin:$home/.docker/bin") ;;
        *) fail "$shell: Docker directory was not appended once: $actual" ;;
        esac
        [ "$(printf '%s\n' "$actual" | tr ':' '\n' | grep -cFx "$brew/bin")" -eq 1 ] ||
            fail "$shell: duplicated Homebrew entry: $actual"
    done
    if command -v zsh >/dev/null 2>&1; then
        mkdir -p "$home/.config/shell"
        ln -s "$DOTDIR/.config/shell/path.sh" "$home/.config/shell/path.sh"
        ln -s "$DOTDIR/.zshenv" "$home/.zshenv"
        actual=$(HOME="$home" ZDOTDIR="$home" PATH=/usr/bin:/bin \
            "$(command -v zsh)" -c 'printf "%s\n" "$DOTFILES_NIX_PROFILE"')
        [ "$actual" = "$home/.local/state/nix/profiles/dotfiles" ] ||
            fail "non-interactive zsh did not load the Nix profile path"
    fi
    printf 'ok - path.sh prioritizes Homebrew and GNU make and stays idempotent\n'
}

test_nix_path_and_certificates() {
    local root="$TEST_ROOT/nix-path"
    local home="$root/home" state="$root/state"
    local result cert os_bin
    cert="$root/etc/pki/tls/certs/ca-bundle.crt"
    os_bin="$root/run/current-system/sw/bin"
    mkdir -p "$home/.nix-profile/bin" "$state/nix/profile/bin" "$root/go/bin" \
        "$root/nix/var/nix/profiles/default/bin" "$os_bin" "$(dirname "$cert")"
    : > "$cert"
    # Relocate the system paths for this test without touching /nix or /etc.
    sed -e "s@/run/current-system/sw/bin@$os_bin@g" \
        -e "s@/nix/var/nix/profiles/default@$root/nix/var/nix/profiles/default@g" \
        -e "s@ /etc/ssl/@ $root/etc/ssl/@g" \
        -e "s@ /etc/pki/@ $root/etc/pki/@g" \
        "$DOTDIR/.config/shell/path.sh" > "$root/path.sh"
    printf '#!/bin/sh\necho nix\n' > "$root/nix/var/nix/profiles/default/bin/nix"
    chmod +x "$root/nix/var/nix/profiles/default/bin/nix"
    result=$(HOME="$home" XDG_STATE_HOME="$state" GOPATH="$root/go" NIX_SSL_CERT_FILE= SSL_CERT_FILE= \
        PATH="/usr/bin:$os_bin:/bin" /bin/sh -c '
            . "$1"
            printf "%s\n%s\n%s\n" "$PATH" "$NIX_SSL_CERT_FILE" "$(command -v nix)"
        ' sh "$root/path.sh")
    case "$result" in
        "$state/nix/profiles/dotfiles/bin:$home/.local/share/mise/shims:$home/.local/bin:$home/.bin:$root/go/bin:$state/nix/profile/bin:$home/.nix-profile/bin:$root/nix/var/nix/profiles/default/bin:"*":/usr/bin:$os_bin:/bin"$'\n'"$cert"$'\n'"$root/nix/var/nix/profiles/default/bin/nix") ;;
        *) fail "unexpected Nix profile, certificate or PATH: $result" ;;
    esac
    result=$(HOME="$home" XDG_STATE_HOME="$state" GOBIN="$root/go/bin" NIX_SSL_CERT_FILE="$cert" \
        PATH=/usr/bin:/bin /bin/sh -c '
            . "$1"
            printf "%s\n%s\n" "$PATH" "$NIX_SSL_CERT_FILE"
        ' sh "$DOTDIR/.config/shell/path.sh")
    case "$result" in
        "$state/nix/profiles/dotfiles/bin:$home/.local/share/mise/shims:$home/.local/bin:$home/.bin:$root/go/bin:$state/nix/profile/bin:$home/.nix-profile/bin:"*$'\n'"$cert") ;;
        *) fail "real path.sh did not add personal Nix and Go directories or preserve the certificate: $result" ;;
    esac
    printf 'ok - path.sh finds daemon and personal Nix profiles, Go commands and TLS certificates\n'
}

test_shell_starship_startup() {
    local bin profile shims bash_bin zsh_bin inherited login_path check_tools
    setup_case
    cp "$DOTDIR/.bashrc" "$DOTDIR/.bash_profile" "$DOTDIR/.zshrc" "$DOTDIR/.zprofile" "$REPO/"
    cp "$DOTDIR/.config/shell/path.sh" "$REPO/.config/shell/path.sh"
    run_installer --skip-tools
    profile="$HOME_DIR/.local/state/nix/profiles/dotfiles/bin"
    shims="$HOME_DIR/.local/share/mise/shims"
    bin="$HOME_DIR/.local/bin"
    mkdir -p "$profile" "$bin" "$HOME_DIR/venv/bin"
    printf '#!/bin/sh\nexit 1\n' > "$bin/ssh-add"
    cat > "$profile/starship" <<'EOF'
#!/bin/sh
[ "$1" = init ] || exit 1
printf '%s\n' "$2" >> "$HOME/starship-init.log"
printf '%s\n' 'STARSHIP_INIT_LOADED=yes'
EOF
    chmod +x "$bin/ssh-add" "$profile/starship"
    cp "$MOCK_BIN/fake-mise" "$profile/mise"
    printf '#!/bin/sh\nexit 99\n' > "$bin/mise"
    printf '#!/bin/sh\necho nix-gh\n' > "$profile/gh"
    chmod +x "$bin/mise" "$profile/gh"
    HOME="$HOME_DIR" PATH="$profile:$SYSTEM_BIN" "$profile/mise" -C "$HOME_DIR" install
    HOME="$HOME_DIR" PATH="$profile:$SYSTEM_BIN" "$profile/mise" -C "$HOME_DIR" reshim
    ln -s "$bin/mise" "$shims/gh"
    check_tools='[ "$(gh)" = nix-gh ] && [ "$(mise --version)" = mise ] &&
        [ "$(node)" = node ] && [ "$(pnpm --version)" = pnpm ] && [ "$(go)" = go ]'
    bash_bin=$(command -v bash)
    HOME="$HOME_DIR" PATH="$SYSTEM_BIN" TERM=dumb \
        "$bash_bin" --noprofile --rcfile "$HOME_DIR/.bashrc" -ic \
        "$check_tools"' && [ "$STARSHIP_INIT_LOADED" = yes ] && [ "$EDITOR" = vim ] && [ "$MISE_ACTIVATE_SHIMS" = false ]' >> "$OUTPUT" 2>&1
    assert_contains "$HOME_DIR/starship-init.log" bash
    assert_contains "$HOME_DIR/mise-activate.log" bash
    HOME="$HOME_DIR" PATH="$SYSTEM_BIN" \
        "$bash_bin" --noprofile --norc -c '. "$HOME/.bash_profile"; '"$check_tools" >> "$OUTPUT" 2>&1

    if zsh_bin=$(command -v zsh); then
        inherited="$HOME_DIR/venv/bin:$profile:$shims:$SYSTEM_BIN"
        HOME="$HOME_DIR" ZDOTDIR="$HOME_DIR" PATH="$inherited" TERM=dumb \
            "$zsh_bin" -ic "$check_tools"' && [ "${PATH%%:*}" = "$1" ] && [ "$STARSHIP_INIT_LOADED" = yes ] && [ "$MISE_ACTIVATE_SHIMS" = false ]' \
            zsh "$HOME_DIR/venv/bin" >> "$OUTPUT" 2>&1
        HOME="$HOME_DIR" ZDOTDIR="$HOME_DIR" PATH="$inherited" \
            "$zsh_bin" -c "$check_tools"' && [ "$PATH" = "$1" ]' zsh "$inherited" >> "$OUTPUT" 2>&1
        # Model the order path_helper can leave before the user .zprofile.
        login_path="/usr/bin:/bin:$profile"
        HOME="$HOME_DIR" ZDOTDIR="$HOME_DIR" PATH="$login_path" \
            "$zsh_bin" -lc "$check_tools"' && [ "${PATH%%:*}" = "$1" ]' zsh "$profile" >> "$OUTPUT" 2>&1
        # Model another PATH change between login profile and prompt startup.
        mkdir -p "$HOME_DIR/.config/vite-plus"
        printf '%s\n' 'if [[ -o interactive ]]; then export PATH="/usr/bin:/bin:$PATH"; fi' \
            > "$HOME_DIR/.config/vite-plus/env"
        HOME="$HOME_DIR" ZDOTDIR="$HOME_DIR" PATH="$login_path" TERM=dumb \
            "$zsh_bin" -lic "$check_tools"' && [ "${PATH%%:*}" = "$1" ] && [ "$STARSHIP_INIT_LOADED" = yes ]' \
            zsh "$profile" >> "$OUTPUT" 2>&1
        assert_contains "$HOME_DIR/starship-init.log" zsh
        assert_contains "$HOME_DIR/mise-activate.log" zsh
    fi
    printf 'ok - shell startup initializes Starship and restores PATH priority in login zsh\n'
}

test_legacy_migration() {
    setup_case
    printf 'shell state\n' > "$REPO/.config/shell/extra.conf"
    printf 'hidden state\n' > "$REPO/.config/shell/.private"
    printf 'mise state\n' > "$REPO/.config/mise/other.toml"
    printf 'herdr state\n' > "$REPO/.config/herdr/other.toml"
    printf 'auth state\n' > "$REPO/.config/gh/hosts.yml"
    ln -s "$REPO/.config" "$HOME_DIR/.config"
    run_installer
    assert_file "$REPO/.config/shell/path.sh"
    assert_file "$REPO/.config/herdr/config.toml"
    assert_file "$HOME_DIR/.config/shell/extra.conf"
    assert_file "$HOME_DIR/.config/shell/.private"
    assert_file "$HOME_DIR/.config/mise/other.toml"
    assert_file "$HOME_DIR/.config/herdr/other.toml"
    assert_file "$HOME_DIR/.config/gh/hosts.yml"
    [ -L "$HOME_DIR/.config/shell/path.sh" ] || fail "managed path was not linked"
    printf 'ok - legacy .config migration preserves managed files and moves unmanaged state\n'
}

test_mise_migration() {
    setup_case
    mkdir -p "$HOME_DIR/.config/mise" "$HOME_DIR/.local/bin" "$HOME_DIR/.local/share/mise/installs"
    ln -s "$REPO/.config/mise/global.toml" "$HOME_DIR/.config/mise/config.toml"
    printf '#!/bin/sh\nexit 99\n' > "$HOME_DIR/.local/bin/mise"
    chmod +x "$HOME_DIR/.local/bin/mise"
    : > "$HOME_DIR/.local/share/mise/installs/keep"
    run_installer
    [ -L "$HOME_DIR/.config/mise/config.toml" ] || fail "mise config link was not kept"
    assert_file "$HOME_DIR/.local/bin/mise"
    assert_file "$HOME_DIR/.local/share/mise/installs/keep"
    assert_contains "$HOME_DIR/mise.log" install
    [ "$(readlink "$HOME_DIR/.local/share/mise/shims/node")" = "$HOME_DIR/.local/state/nix/profiles/dotfiles/bin/mise" ] ||
        fail "mise shims still target the old binary"
    rm "$HOME_DIR/.config/mise/config.toml"
    printf 'personal\n' > "$HOME_DIR/.config/mise/config.toml"
    git config --file "$HOME_DIR/.gitconfig" credential.https://github.com.helper \
        "!$HOME_DIR/.local/share/mise/installs/gh/2.0.0/bin/gh auth git-credential"
    run_installer --skip-tools
    assert_contains "$HOME_DIR"/.dotbackup/*/.config/mise/config.toml personal
    assert_contains "$OUTPUT" "mise-managed gh credential helper"
    assert_contains "$HOME_DIR/.gitconfig" "/mise/installs/gh/2.0.0/bin/gh"
    printf 'ok - mise migration keeps data, prefers Nix mise and warns about old gh credentials\n'
}

test_nix_bootstrap_modes() {
    setup_case
    mkdir -p "$DOTFILES_SYSTEMD_RUNTIME_DIR"
    TEST_KERNEL=microsoft-standard-WSL2 run_installer --dry-run
    assert_contains "$OUTPUT" "https://channels.nixos.org/nix-latest/nix-installer"
    assert_contains "$OUTPUT" "install --no-confirm --no-modify-profile"
    rmdir "$DOTFILES_SYSTEMD_RUNTIME_DIR"
    TEST_KERNEL=microsoft-standard-WSL2 TEST_ARCH=aarch64 run_installer --dry-run
    assert_contains "$OUTPUT" "https://nixos.org/nix/install"
    assert_contains "$OUTPUT" "NIX_INSTALLER_NO_MODIFY_PROFILE=1"
    assert_contains "$OUTPUT" "install.sh --no-daemon"
    TEST_OS=Darwin TEST_ARCH=arm64 run_installer --dry-run
    assert_contains "$OUTPUT" "install --no-confirm --no-modify-profile"
    TEST_OS=Darwin TEST_ARCH=x86_64 run_installer --dry-run
    assert_contains "$OUTPUT" "https://releases.nixos.org/nix/nix-2.35.2/install"
    assert_contains "$OUTPUT" "install.sh --daemon --yes --no-channel-add"
    if grep -F "NIX_INSTALLER_NO_MODIFY_PROFILE" "$OUTPUT" >/dev/null; then
        fail "the Intel Mac daemon installer cannot honor the profile setting"
    fi
    [ ! -e "$HOME_DIR/curl.log" ] || fail "bootstrap dry-run downloaded an installer"
    printf 'ok - Nix bootstrap selects the installer for systemd, non-systemd and both Macs\n'
}

test_nix_profile_updates() {
    local profile
    setup_case
    profile="$HOME_DIR/custom-state/nix/profiles/dotfiles"
    XDG_STATE_HOME="$HOME_DIR/custom-state" run_installer
    [ -x "$profile/bin/nvim" ] || fail "profile did not expose Neovim"
    XDG_STATE_HOME="$HOME_DIR/custom-state" run_installer
    [ "$(wc -l < "$HOME_DIR/profile.log")" -eq 1 ] || fail "rerun created another profile generation"
    FAKE_NIX_BUILD_FAIL=1 FAKE_PROFILE_VERSION=2 XDG_STATE_HOME="$HOME_DIR/custom-state" expect_failure
    assert_contains "$OUTPUT" "mock Nix build failed"
    [ "$(readlink "$profile")" = "$HOME_DIR/fake-store/dotfiles-1" ] || fail "failed build changed profile"
    assert_clean_tool_staging
    FAKE_PROFILE_VERSION=2 XDG_STATE_HOME="$HOME_DIR/custom-state" run_installer
    [ "$(readlink "$profile")" = "$HOME_DIR/fake-store/dotfiles-2" ] || fail "new build did not replace profile"
    assert_clean_tool_staging
    printf 'ok - Nix profile application is idempotent and keeps the last working generation on failure\n'
}

test_legacy_nix_commands() {
    setup_case
    FAKE_NIX_VERSION=2.29.1 FAKE_NIX_PROFILE_COMMAND=install FAKE_SPLIT_NIX_ENV=1 run_installer
    assert_contains "$HOME_DIR/nix-profile-command.log" install
    assert_file "$HOME_DIR/profile.log"
    printf 'ok - older Nix uses profile install and can find nix-env separately on PATH\n'
}

test_agent_settings() {
    setup_case
    mkdir -p "$HOME_DIR/.codex"
    printf '[projects."/existing"]\ntrust_level = "trusted"\n' > "$HOME_DIR/.codex/config.toml"
    WSL_DISTRO_NAME=Ubuntu run_installer --dry-run --skip-tools
    assert_contains "$OUTPUT" "Apply writable config: $HOME_DIR/.claude/settings.json"
    assert_contains "$OUTPUT" "WSL voice input requires WSLg"
    [ ! -e "$HOME_DIR/.claude" ] || fail "dry run created the Claude config directory"

    run_installer --skip-tools
    cmp "$REPO/.claude/settings.json" "$HOME_DIR/.claude/settings.json"
    [ ! -L "$HOME_DIR/.claude/settings.json" ] || fail "Claude settings must be writable locally"
    for config in .claude/keybindings.json .claude/statusline.sh; do
        [ -L "$HOME_DIR/$config" ] || fail "expected an individual link for $config"
    done
    cmp "$REPO/.codex/dotfiles.config.toml" "$HOME_DIR/.codex/dotfiles.config.toml"
    [ ! -L "$HOME_DIR/.codex/dotfiles.config.toml" ] || fail "Codex profile must be writable locally"
    assert_contains "$HOME_DIR/.codex/config.toml" 'trust_level = "trusted"'

    printf '{"language":"English","theme":"light","model":"sonnet","env":{"KEEP":"yes"},"statusLine":{"command":"before"}}\n' \
        > "$HOME_DIR/.claude/settings.json"
    cp "$HOME_DIR/.claude/settings.json" "$CASE_ROOT/settings.before"
    run_installer --skip-tools
    assert_contains "$OUTPUT" "warning: jq is unavailable"
    cmp "$HOME_DIR/.claude/settings.json" "$CASE_ROOT/settings.before"
    cat > "$MOCK_BIN/jq" <<'EOF'
#!/bin/sh
printf '%s\n' "${MISE_NOT_FOUND_AUTO_INSTALL:-unset}" > "$HOME/jq-shim-auto-install"
exit 1
EOF
    chmod +x "$MOCK_BIN/jq"
    MISE_NOT_FOUND_AUTO_INSTALL=true run_installer --skip-tools
    assert_contains "$OUTPUT" "warning: jq is unavailable"
    [ "$(cat "$HOME_DIR/jq-shim-auto-install")" = false ] || fail "jq probe did not disable mise auto-install"
    cmp "$HOME_DIR/.claude/settings.json" "$CASE_ROOT/settings.before"
    rm "$MOCK_BIN/jq"
    ln -s "$TEST_JQ" "$MOCK_BIN/jq"
    printf 'history\n' > "$HOME_DIR/.claude/history.jsonl"
    run_installer --dry-run --skip-tools
    assert_contains "$OUTPUT" "Merge Claude Code defaults"
    assert_contains "$HOME_DIR/.claude/settings.json" '"command":"before"'
    rm "$MOCK_BIN/jq"
    run_installer
    [ -x "$HOME_DIR/.local/state/nix/profiles/dotfiles/bin/jq" ] || fail "Nix did not supply jq"
    HOME="$HOME_DIR" "$TEST_JQ" -e '
        .language == "English" and .theme == "light" and .model == "sonnet" and
        .env.KEEP == "yes" and (.statusLine.command | contains("statusline.sh"))
    ' "$HOME_DIR/.claude/settings.json" >/dev/null || fail "Claude settings were not merged"
    assert_contains "$HOME_DIR/.claude/history.jsonl" "history"
    assert_contains "$HOME_DIR"/.dotbackup/*/.claude/settings.json '"command":"before"'
    run_installer --skip-tools
    if grep -F "Apply writable config: $HOME_DIR/.claude/settings.json" "$OUTPUT" >/dev/null; then
        fail "rerun rewrote unchanged Claude settings"
    fi
    printf 'invalid settings\n' > "$HOME_DIR/.claude/settings.json"
    expect_failure --skip-tools
    assert_contains "$HOME_DIR/.claude/settings.json" "invalid settings"
    if compgen -G "$HOME_DIR/.claude/settings.json.*" >/dev/null; then
        fail "failed merge left a staged settings file"
    fi
    printf 'ok - Claude Code settings and Codex profile install without replacing app state\n'
}

assert_clean_tool_staging() {
    if find "$CASE_ROOT/tmp" -name 'dotfiles-*' -print | grep . >/dev/null; then
        fail "tool installer staging directory was left behind"
    fi
}

test_tools_install_and_rerun() {
    local tool
    setup_case
    run_installer
    for tool in claude codex; do
        [ -x "$HOME_DIR/.local/bin/$tool" ] || fail "$tool was not installed"
        assert_contains "$OUTPUT" "$tool is available: $HOME_DIR/.local/bin/$tool"
    done
    assert_contains "$HOME_DIR/installers.log" "nix args=--no-daemon nomodify=1 nochannel=1"
    assert_contains "$HOME_DIR/installers.log" "claude args=stable noninteractive= dir="
    assert_contains "$HOME_DIR/installers.log" "codex args= noninteractive=1 dir=$HOME_DIR/.local/bin"
    assert_contains "$OUTPUT" "Next: sign in to GitHub with gh"
    assert_clean_tool_staging
    : > "$HOME_DIR/curl.log"
    mkdir -p "$HOME_DIR/.config/gh"
    printf 'github.com:\n' > "$HOME_DIR/.config/gh/hosts.yml"
    run_installer
    for tool in claude codex; do
        assert_contains "$OUTPUT" "$tool is already available"
    done
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded an installer again"
    if grep -F "gh auth login" "$OUTPUT" >/dev/null; then
        fail "sign-in steps were shown although gh is already signed in"
    fi
    printf 'ok - Nix, Claude Code and Codex are installed once and reused on rerun\n'
}

test_antigravity_keeps_shell_profiles() {
    setup_case
    ZDOTDIR="$HOME_DIR" XDG_CONFIG_HOME="$HOME_DIR/.config" \
        run_installer
    assert_contains "$OUTPUT" "agy is available: $HOME_DIR/.local/bin/agy"
    assert_contains "$HOME_DIR/installers.log" "antigravity args=--dir $HOME_DIR/.local/bin home=$CASE_ROOT/tmp/dotfiles-antigravity."
    if grep -r -F 'agy profile edit' "$REPO" "$HOME_DIR/.bashrc" "$HOME_DIR/.zshrc" >/dev/null; then
        fail "the Antigravity installer edited a managed shell profile"
    fi
    [ ! -e "$HOME_DIR/.config/fish" ] || fail "the Antigravity installer wrote to the real config directory"
    assert_clean_tool_staging
    : > "$HOME_DIR/curl.log"
    run_installer
    assert_contains "$OUTPUT" "agy is already available: $HOME_DIR/.local/bin/agy"
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded an installer again"
    printf 'ok - Antigravity CLI is installed once without editing shell profiles\n'
}

test_vite_plus_install_and_rerun() {
    local executable
    setup_case
    executable="$HOME_DIR/.local/share/vite-plus/bin/vp"
    VP_HOME="$CASE_ROOT/elsewhere" run_installer
    assert_contains "$OUTPUT" "vp is available: $executable"
    assert_contains "$HOME_DIR/installers.log" "vite-plus ci=1 node=no pm=no nomodify=1 vp_home="
    if grep -F "$CASE_ROOT/elsewhere" "$HOME_DIR/installers.log" >/dev/null; then
        fail "VP_HOME from the caller reached the Vite+ installer"
    fi
    assert_clean_tool_staging
    : > "$HOME_DIR/curl.log"
    run_installer
    assert_contains "$OUTPUT" "$executable is already available"
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded an installer again"
    printf 'ok - Vite+ is installed once without editing shell profiles or managing Node.js\n'
}

test_cf_install_and_update() {
    local pnpm_home bin_dir shell
    setup_case
    pnpm_home="$HOME_DIR/custom pnpm"
    bin_dir="$pnpm_home/bin"
    PNPM_HOME="$pnpm_home" run_installer <<<"installer stdin"
    assert_contains "$OUTPUT" "cf is available: $bin_dir/cf"
    [ -x "$bin_dir/cf" ] || fail "cf was not installed"

    PNPM_HOME="$pnpm_home" FAKE_CF_LATEST=1.1.0 run_installer
    [ "$(grep -cF 'add --global cf@latest' "$HOME_DIR/pnpm.log")" -eq 2 ] ||
        fail "the installer did not request cf@latest on both runs"
    for shell in sh bash zsh; do
        command -v "$shell" >/dev/null 2>&1 || continue
        HOME="$HOME_DIR" PNPM_HOME="$pnpm_home" PATH=/usr/bin:/bin "$(command -v "$shell")" -c '
            . "$1"
            [ "$PNPM_HOME" = "$2" ] && [ "$(command -v cf)" = "$2/bin/cf" ] && [ "$(cf --version)" = 1.1.0 ]
        ' "$shell" "$DOTDIR/.config/shell/path.sh" "$pnpm_home" || fail "$shell cannot run cf from the custom PNPM_HOME"
    done
    printf 'ok - cf follows the latest tag on rerun and is executable from the shared PATH\n'
}

test_cf_failure_continues() {
    local tool
    setup_case
    FAKE_PNPM_FAIL=1 run_installer
    assert_contains "$OUTPUT" "warning: pnpm could not install or update cf@latest; continuing"
    for tool in claude codex agy; do
        [ -x "$HOME_DIR/.local/bin/$tool" ] || fail "$tool was skipped after pnpm failed"
    done
    assert_file "$HOME_DIR/npx.log"
    assert_file "$HOME_DIR/.claude/settings.json"
    assert_file "$HOME_DIR/.codex/dotfiles.config.toml"
    assert_contains "$OUTPUT" "Dotfiles installation completed"
    printf 'ok - a failed cf install warns and the rest of the setup runs\n'
}

test_tools_dry_run_and_skip() {
    setup_case
    printf '# personal zshenv\n' > "$HOME_DIR/.zshenv"
    run_installer --dry-run
    assert_contains "$OUTPUT" "Install nix with the official installer: https://nixos.org/nix/install"
    assert_contains "$OUTPUT" "profile add --profile"
    assert_contains "$OUTPUT" "Install claude with the official installer: https://claude.ai/install.sh"
    assert_contains "$OUTPUT" "Install codex with the official installer: https://chatgpt.com/codex/install.sh"
    assert_contains "$OUTPUT" "Install antigravity with the official installer: https://antigravity.google/cli/install.sh"
    assert_contains "$OUTPUT" "Install vite-plus with the official installer: https://vite.plus"
    assert_contains "$OUTPUT" "--config.minimum-release-age-exclude=cf add --global cf@latest"
    assert_contains "$OUTPUT" "$HOME_DIR/.local/state/nix/profiles/dotfiles/bin/mise -C $HOME_DIR install"
    assert_contains "$OUTPUT" "MISE_ACTIVATE_AGGRESSIVE=1"
    [ ! -e "$HOME_DIR/mise.log" ] || fail "dry-run ran mise"
    assert_contains "$OUTPUT" "$HOME_DIR/.local/share/pnpm/bin/cf --version"
    assert_contains "$OUTPUT" "Back up: $HOME_DIR/.zshenv -> $HOME_DIR/.dotbackup/"
    assert_contains "$HOME_DIR/.zshenv" "personal zshenv"
    [ ! -e "$HOME_DIR/.dotbackup" ] || fail "dry-run created a backup"
    [ ! -e "$HOME_DIR/pnpm.log" ] || fail "dry-run ran pnpm"
    assert_contains "$OUTPUT" "Link: $HOME_DIR/.config/starship.toml"
    [ ! -e "$HOME_DIR/.config/starship.toml" ] || fail "dry-run linked the Starship config"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "dry-run downloaded a tool installer"
    printf 'ok - dry-run reports tool installers without downloading\n'

    setup_case
    run_installer --skip-tools
    assert_contains "$OUTPUT" "Skip tool installation"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "--skip-tools downloaded a tool installer"
    [ ! -e "$HOME_DIR/profile.log" ] || fail "--skip-tools activated a Nix profile"
    [ ! -e "$HOME_DIR/mise.log" ] || fail "--skip-tools ran mise"
    [ -L "$HOME_DIR/.config/mise/config.toml" ] || fail "--skip-tools did not link mise config"
    [ ! -e "$HOME_DIR/pnpm.log" ] || fail "--skip-tools ran pnpm"
    [ -L "$HOME_DIR/.config/starship.toml" ] || fail "--skip-tools did not link the Starship config"
    [ -L "$HOME_DIR/.zshenv" ] || fail "--skip-tools did not link the zsh environment file"
    if grep -F "gh auth login" "$OUTPUT" >/dev/null; then
        fail "--skip-tools printed gh sign-in steps"
    fi
    printf 'ok - --skip-tools skips optional tools and still links the Starship config\n'
}

test_herdr_core_opt_in() {
    local url=https://releases.herdr.dev/core/install.sh
    setup_case
    run_installer
    if grep -F "$url" "$HOME_DIR/curl.log" >/dev/null 2>&1; then
        fail "herdr-core was downloaded without --with-herdr-core"
    fi
    [ -L "$HOME_DIR/.config/herdr-core/config.toml" ] || fail "herdr-core config.toml was not linked"
    [ -L "$HOME_DIR/.config/herdr-core/templates" ] || fail "herdr-core templates were not linked"
    assert_file "$HOME_DIR/.config/herdr-core/templates/reviewer.md"
    printf 'ok - herdr-core settings are linked and hc is not installed by default\n'

    run_installer --with-herdr-core
    assert_contains "$HOME_DIR/installers.log" "herdr-core dir=$HOME_DIR/.local/bin version="
    assert_contains "$OUTPUT" "herdr-core is available: $HOME_DIR/.local/bin/herdr-core"
    [ -L "$HOME_DIR/.local/bin/hc" ] || fail "hc was not linked beside herdr-core"
    assert_clean_tool_staging
    : > "$HOME_DIR/curl.log"
    run_installer --with-herdr-core
    assert_contains "$OUTPUT" "herdr-core is already available: $HOME_DIR/.local/bin/herdr-core"
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded the herdr-core installer again"
    printf 'ok - --with-herdr-core installs hc once and leaves updates to hc\n'

    setup_case
    run_installer --dry-run --with-herdr-core
    assert_contains "$OUTPUT" "Install herdr-core with the official installer: $url"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "dry-run downloaded the herdr-core installer"
    run_installer --skip-tools --with-herdr-core
    assert_contains "$OUTPUT" "Skip herdr-core installation: --skip-tools takes precedence"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "--skip-tools downloaded the herdr-core installer"
    printf 'ok - dry-run and --skip-tools do not download herdr-core\n'
}

test_tool_failures() {
    setup_case
    FAKE_CURL_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "cannot download the nix installer"
    assert_clean_tool_staging
    FAKE_INSTALLER_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "the official nix installer failed"
    assert_clean_tool_staging
    FAKE_INSTALLER_NO_BIN=1 expect_failure
    assert_contains "$OUTPUT" "Nix was installed but is not on PATH"
    assert_clean_tool_staging
    FAKE_MISE_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "mise could not install its tools"
    [ ! -e "$HOME_DIR/pnpm.log" ] || fail "cf ran after mise failed"
    run_installer
    [ -x "$HOME_DIR/.local/bin/codex" ] || fail "retry after installer failure failed"
    printf 'ok - download and installer failures stop safely and can be retried\n'

    setup_case
    printf '#!/bin/sh\nexit 1\n' > "$MOCK_BIN/claude"
    chmod +x "$MOCK_BIN/claude"
    expect_failure
    assert_contains "$OUTPUT" "claude is on PATH but cannot start: $MOCK_BIN/claude"
    printf 'ok - an existing command that cannot start is reported instead of reused\n'

    setup_case
    CODEX_INSTALL_DIR="$CASE_ROOT/elsewhere" run_installer
    assert_contains "$HOME_DIR/installers.log" "codex args= noninteractive=1 dir=$HOME_DIR/.local/bin"
    printf 'ok - CODEX_INSTALL_DIR from the caller does not move Codex off PATH\n'
}

test_tool_interrupt_cleans_up() {
    local phase=$1 ready pid waited=0 status=0
    local installer_sleep= build_sleep=
    setup_case
    case "$phase" in
        installer) ready="$HOME_DIR/installers.log"; installer_sleep=60 ;;
        build) ready="$HOME_DIR/nix-build.pid"; build_sleep=60 ;;
    esac
    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" \
        TEST_BIN="$MOCK_BIN" TEST_SYSTEM_BIN="$SYSTEM_BIN" TEST_OS="$TEST_OS" TEST_ARCH="$TEST_ARCH" \
        TMPDIR="$CASE_ROOT/tmp" FAKE_INSTALLER_SLEEP="$installer_sleep" FAKE_NIX_BUILD_SLEEP="$build_sleep" \
        "$REPO/.bin/install.sh" > "$OUTPUT" 2>&1 &
    pid=$!
    while [ ! -s "$ready" ]; do
        [ "$waited" -lt 100 ] || fail "fake Nix $phase did not start"
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM "$pid"
    waited=0
    while kill -0 "$pid" 2>/dev/null; do
        [ "$waited" -lt 50 ] || { kill -KILL "$pid"; fail "installer did not exit promptly on TERM"; }
        sleep 0.1
        waited=$((waited + 1))
    done
    wait "$pid" || status=$?
    [ "$status" -eq 143 ] || fail "expected exit status 143 on TERM, got $status"
    [ ! -e "$HOME_DIR/profile.log" ] || fail "interrupted Nix $phase activated the profile"
    assert_clean_tool_staging
    printf 'ok - TERM during Nix %s exits promptly and cleans staging\n' "$phase"
}

test_agent_skills() {
    local manifest
    setup_case
    cat > "$REPO/agent-skills.json" <<'EOF'
{
  "agents": ["claude-code", "codex"],
  "sources": [
    { "source": "owner/one", "skills": ["alpha", "beta"] },
    { "source": "owner/two", "ref": "v1.2.0", "skills": ["gamma"] }
  ]
}
EOF
    FAKE_NPX_FAIL_SOURCE=owner/one run_installer
    assert_contains "$HOME_DIR/npx.log" \
        "--yes skills@latest add owner/one --global --yes --agent claude-code --agent codex --skill alpha --skill beta"
    assert_contains "$HOME_DIR/npx.log" \
        "--yes skills@latest add owner/two@v1.2.0 --global --yes --agent claude-code --agent codex --skill gamma"
    assert_contains "$OUTPUT" "could not install agent skills from owner/one"
    assert_contains "$OUTPUT" "some agent skills were not installed: owner/one"
    assert_contains "$OUTPUT" "Dotfiles installation completed"
    printf 'ok - agent skills are installed per source and one failure does not stop the rest\n'

    for manifest in \
        '{"agents": [], "sources": []}' \
        '{"agents": ["codex"], "sources": [{"source": "owner/one", "skills": []}]}' \
        '{"agents": ["codex"], "sources": [{"source": "owner/one; rm -rf ~", "skills": ["a"]}]}'; do
        printf '%s\n' "$manifest" > "$REPO/agent-skills.json"
        expect_failure
        assert_contains "$OUTPUT" "invalid agent skills list"
    done
    rm "$REPO/agent-skills.json"
    expect_failure
    assert_contains "$OUTPUT" "agent skills list not found"
    printf 'ok - a malformed or missing agent skills list stops the installer\n'

    setup_case
    run_installer --dry-run
    assert_contains "$OUTPUT" "Install agent skills from agent-skills.json"
    [ ! -e "$HOME_DIR/npx.log" ] || fail "dry-run ran the skills CLI"
    run_installer --skip-tools
    [ ! -e "$HOME_DIR/npx.log" ] || fail "--skip-tools ran the skills CLI"
    printf 'ok - dry-run and --skip-tools do not install agent skills\n'
}

# Offline stand-ins for the Windows side seen from WSL: cmd.exe answers
# USERPROFILE and LOCALAPPDATA, and powershell.exe records its command and
# creates the app the way the official install.ps1 does.
write_fake_windows() {
    WIN_HOME="$CASE_ROOT/Windows 利用者"
    mkdir -p "$WIN_HOME/AppData/Local"
    cat > "$MOCK_BIN/cmd.exe" <<'EOF'
#!/bin/sh
[ "$#" -eq 4 ] && [ "$1 $2 $3" = '/d /u /c' ] || exit 2
case "$4" in
    'set USERPROFILE') printf '%s\r\n' 'USERPROFILE=C:\Users\利用者' ;;
    'set LOCALAPPDATA') printf '%s\r\n' 'LOCALAPPDATA=C:\Users\利用者\AppData\Local' 'LOCALAPPDATA_OTHER=C:\x' ;;
    *) exit 2 ;;
esac | iconv -f UTF-8 -t UTF-16LE
EOF
    cat > "$MOCK_BIN/wslpath" <<'EOF'
#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = -u ] || exit 2
case "$2" in
    'C:\Users\利用者') printf '%s\n' "$WIN_HOME" ;;
    'C:\Users\利用者\AppData\Local') printf '%s\n' "$WIN_HOME/AppData/Local" ;;
    *) exit 2 ;;
esac
EOF
    cat > "$MOCK_BIN/powershell.exe" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/powershell.log"
[ -z "${FAKE_POWERSHELL_FAIL:-}" ] || exit 1
app="$WIN_HOME/AppData/Local/Programs/herdr-app"
mkdir -p "$app"
printf '#!/bin/sh\necho herdr-app 0.0.0\n' > "$app/herdr-app.exe"
chmod +x "$app/herdr-app.exe"
EOF
    chmod +x "$MOCK_BIN/cmd.exe" "$MOCK_BIN/wslpath" "$MOCK_BIN/powershell.exe"
    export WIN_HOME
}

test_herdr_app_wsl() {
    local settings
    setup_case
    write_fake_windows
    settings="$WIN_HOME/.config/herdr-app/settings.json"
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 WSL_DISTRO_NAME= run_installer
    [ ! -e "$HOME_DIR/powershell.log" ] || fail "herdr-app was installed without --with-herdr-app"
    [ ! -e "$settings" ] || fail "herdr-app settings were written without --with-herdr-app"
    printf 'ok - herdr-app is not installed or configured by default\n'

    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 WSL_DISTRO_NAME=Ubuntu run_installer --dry-run --with-herdr-app
    assert_contains "$OUTPUT" "Install herdr-app on Windows with the official installer: https://releases.herdr.dev/app/install.ps1"
    [ ! -e "$HOME_DIR/powershell.log" ] || fail "dry-run ran PowerShell"
    [ ! -e "$settings" ] || fail "dry-run wrote herdr-app settings"

    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 WSL_DISTRO_NAME=Ubuntu run_installer --with-herdr-app
    assert_contains "$HOME_DIR/powershell.log" "-NoProfile -ExecutionPolicy Bypass -Command"
    assert_contains "$HOME_DIR/powershell.log" "Invoke-RestMethod 'https://releases.herdr.dev/app/install.ps1'"
    assert_contains "$OUTPUT" "herdr-app is available on Windows: $WIN_HOME/AppData/Local/Programs/herdr-app/herdr-app.exe"
    [ "$("$TEST_JQ" -r '.wsl + " " + .worktrees.directory' "$settings")" = "Ubuntu ~/.herdr/worktrees" ] ||
        fail "herdr-app settings did not select the distro and worktree directory"
    printf 'ok - --with-herdr-app installs the Windows app from WSL and selects the distro\n'

    printf '{"zoom":1.2,"wsl":"Debian","worktrees":{"directory":"~/wt"}}\n' > "$settings"
    : > "$HOME_DIR/powershell.log"
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 WSL_DISTRO_NAME=Ubuntu run_installer --with-herdr-app
    [ ! -s "$HOME_DIR/powershell.log" ] || fail "rerun ran the Windows installer again"
    assert_contains "$OUTPUT" "herdr-app is already available on Windows"
    [ "$("$TEST_JQ" -c . "$settings")" = '{"worktrees":{"directory":"~/wt"},"wsl":"Debian","zoom":1.2}' ] ||
        fail "herdr-app settings merge replaced personal values"
    find "$HOME_DIR/.dotbackup" -path '*/herdr-app/settings.json' | grep . >/dev/null ||
        fail "the previous herdr-app settings were not backed up"
    printf 'ok - rerun keeps the app and personal herdr-app settings\n'

    setup_case
    write_fake_windows
    FAKE_POWERSHELL_FAIL=1 TEST_KERNEL=5.15.0-microsoft-standard-WSL2 expect_failure --with-herdr-app
    assert_contains "$OUTPUT" "the official herdr-app installer failed"
    printf 'ok - a failed Windows installer stops the installer\n'

    setup_case
    write_fake_windows
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 WSL_DISTRO_NAME= run_installer --with-herdr-app
    assert_contains "$OUTPUT" "warning: WSL_DISTRO_NAME is empty"
    [ "$("$TEST_JQ" -r 'has("wsl")' "$WIN_HOME/.config/herdr-app/settings.json")" = false ] ||
        fail "an empty distro name was written to herdr-app settings"
    printf 'ok - an unknown distro name warns instead of selecting a distro\n'

    rm -f "$MOCK_BIN/powershell.exe"
    rm -rf "$WIN_HOME/AppData/Local/Programs"
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 expect_failure --with-herdr-app
    assert_contains "$OUTPUT" "powershell.exe is not on PATH; enable WSL interop and appendWindowsPath"
    printf 'ok - missing Windows commands are reported with the WSL setting to check\n'
}

test_herdr_app_unix() {
    local settings
    setup_case
    settings="$HOME_DIR/.config/herdr-app/settings.json"
    run_installer --with-herdr-app
    assert_contains "$OUTPUT" "herdr-app is available: $HOME_DIR/.local/bin/herdr-app"
    [ ! -e "$HOME_DIR/powershell.log" ] || fail "Linux ran PowerShell"
    [ "$("$TEST_JQ" -c . "$settings")" = '{"worktrees":{"directory":"~/.herdr/worktrees"}}' ] ||
        fail "herdr-app settings on Linux are not the defaults without wsl"
    : > "$HOME_DIR/curl.log"
    run_installer --with-herdr-app
    assert_contains "$OUTPUT" "herdr-app is already available"
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded the herdr-app installer again"
    printf 'ok - --with-herdr-app installs the app on Linux and macOS once\n'

    setup_case
    cp "$TEST_JQ" "$MOCK_BIN/jq"
    run_installer --skip-tools --with-herdr-app
    [ ! -e "$HOME_DIR/curl.log" ] || fail "--skip-tools downloaded the herdr-app installer"
    assert_file "$HOME_DIR/.config/herdr-app/settings.json"
    printf 'ok - --skip-tools skips the app install but still merges its settings\n'

    # The real sysctl would make the result depend on the CI runner.
    setup_case
    cat > "$MOCK_BIN/sysctl" <<'EOF'
#!/bin/sh
[ "$1 $2" = '-n hw.optional.arm64' ] || exit 1
printf '%s\n' "${FAKE_ARM64:-0}"
EOF
    chmod +x "$MOCK_BIN/sysctl"
    TEST_OS=Darwin TEST_ARCH=x86_64 run_installer --dry-run --with-herdr-app
    assert_contains "$OUTPUT" "warning: herdr-app has no build for Intel Macs; skipping it"
    if grep -F "Install herdr-app with the official installer" "$OUTPUT" >/dev/null; then
        fail "herdr-app was planned on an Intel Mac"
    fi
    FAKE_ARM64=1 TEST_OS=Darwin TEST_ARCH=x86_64 run_installer --dry-run --with-herdr-app
    assert_contains "$OUTPUT" "Install herdr-app with the official installer: https://releases.herdr.dev/app/install.sh"
    printf 'ok - herdr-app skips Intel Macs and still installs under Rosetta\n'
}

test_wsl_mtu_install() {
    local wsl=5.15.0-microsoft-standard-WSL2
    setup_case
    cat > "$MOCK_BIN/sudo" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/sudo.log"
EOF
    chmod +x "$MOCK_BIN/sudo"
    mkdir -p "$DOTFILES_SYSTEMD_RUNTIME_DIR"

    TEST_KERNEL=$wsl run_installer --skip-tools
    [ ! -e "$HOME_DIR/sudo.log" ] || fail "the MTU service was installed without --with-wsl-mtu"
    run_installer --skip-tools --with-wsl-mtu
    assert_contains "$OUTPUT" "Skip the WSL MTU service: not running on WSL"
    TEST_KERNEL=$wsl run_installer --dry-run --skip-tools --with-wsl-mtu
    assert_contains "$OUTPUT" "+ sudo systemctl enable dotfiles-wsl-mtu.service"
    [ ! -e "$HOME_DIR/sudo.log" ] || fail "sudo ran outside a real WSL installation"
    printf 'ok - the WSL MTU service is opt-in, WSL-only and skipped by dry-run\n'

    TEST_KERNEL=$wsl run_installer --skip-tools --with-wsl-mtu
    assert_contains "$HOME_DIR/sudo.log" "/system/wsl-mtu/dotfiles-wsl-mtu /usr/local/sbin/dotfiles-wsl-mtu"
    assert_contains "$HOME_DIR/sudo.log" "/etc/systemd/system/dotfiles-wsl-mtu.service"
    assert_contains "$HOME_DIR/sudo.log" "systemctl enable dotfiles-wsl-mtu.service"
    assert_contains "$HOME_DIR/sudo.log" "systemctl restart dotfiles-wsl-mtu.service"
    printf 'ok - --with-wsl-mtu installs root-owned copies and starts the service\n'

    rm -rf "$DOTFILES_SYSTEMD_RUNTIME_DIR"
    TEST_KERNEL=$wsl expect_failure --skip-tools --with-wsl-mtu
    assert_contains "$OUTPUT" "--with-wsl-mtu requires systemd"
    printf 'ok - --with-wsl-mtu explains how to enable systemd\n'
}

test_wsl_mtu_script() {
    local script mtu
    setup_case
    script="$REPO/system/wsl-mtu/dotfiles-wsl-mtu"
    cat > "$MOCK_BIN/ip" <<'EOF'
#!/bin/sh
case "$*" in
    '-4 route show default') echo 'default via 172.18.0.1 dev eth0 proto kernel' ;;
    '-o link show dev eth0') echo "2: eth0: <UP> mtu $FAKE_MTU qdisc mq state UP" ;;
    *) printf '%s\n' "$*" >> "$HOME/ip.log"; [ -z "${FAKE_IP_FAIL:-}" ] ;;
esac
EOF
    chmod +x "$MOCK_BIN/ip"

    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" FAKE_MTU=1280 sh "$script" --once > "$OUTPUT" 2>&1
    [ "$(cat "$HOME_DIR/ip.log")" = 'link set dev eth0 mtu 1360' ] || fail "a small MTU was not raised"
    rm "$HOME_DIR/ip.log"
    for mtu in 1360 1500; do
        HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" FAKE_MTU=$mtu sh "$script" --once > "$OUTPUT" 2>&1
    done
    [ ! -e "$HOME_DIR/ip.log" ] || fail "a sufficient MTU was changed"
    if HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" FAKE_MTU=1280 FAKE_IP_FAIL=1 sh "$script" --once > "$OUTPUT" 2>&1; then
        fail "a failed MTU change was reported as success"
    fi
    assert_contains "$OUTPUT" "could not raise the MTU of eth0 from 1280"
    printf 'ok - the WSL MTU script only raises a too small MTU\n'
}

test_wezterm_install_hint() {
    setup_case
    run_installer --dry-run --skip-tools
    if grep -F "Copy WezTerm settings to Windows" "$OUTPUT" >/dev/null; then
        fail "non-WSL installer printed Windows sync instructions"
    fi
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 run_installer --skip-tools
    assert_contains "$OUTPUT" "Copy WezTerm settings to Windows from WSL: ~/.bin/wezterm-sync-windows"
    [ -L "$HOME_DIR/.bin/wezterm-sync-windows" ] || fail "sync command was not linked"
    [ ! -e "$HOME_DIR/.dotbackup" ] || fail "WSL installer ran the sync"
    printf 'ok - installer links the sync command and prints instructions only on WSL\n'
}

run_wezterm_sync() {
    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" WIN_HOME="$WIN_HOME" \
        TEST_KERNEL="${TEST_KERNEL:-5.15.0-microsoft-standard-WSL2}" \
        "$HOME_DIR/.bin/wezterm-sync-windows" "$@" > "$OUTPUT" 2>&1
}

test_wezterm_windows_sync() {
    local dest backup
    setup_case
    WIN_HOME="$CASE_ROOT/Windows & 利用者"
    dest="$WIN_HOME/.config/wezterm"
    mkdir -p "$WIN_HOME" "$HOME_DIR/.bin" "$REPO/.config/wezterm/modules"
    ln -s "$REPO/.bin/wezterm-sync-windows" "$HOME_DIR/.bin/wezterm-sync-windows"
    printf 'initial\n' > "$REPO/.config/wezterm/wezterm.lua"
    printf 'module\n' > "$REPO/.config/wezterm/modules/.local.lua"

    cat > "$MOCK_BIN/cmd.exe" <<'EOF'
#!/bin/sh
[ "$#" -eq 4 ] && [ "$1 $2 $3" = '/d /u /c' ] && [ "$4" = 'set USERPROFILE' ] || exit 2
printf '%s\r\n' 'USERPROFILE=D:\Users\Windows & 利用者' 'USERPROFILE_OTHER=unused' |
    iconv -f UTF-8 -t UTF-16LE
EOF
    cat > "$MOCK_BIN/wslpath" <<'EOF'
#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = -u ] && [ "$2" = 'D:\Users\Windows & 利用者' ] || exit 2
printf '%s\n' "$WIN_HOME"
EOF
    chmod +x "$MOCK_BIN/cmd.exe" "$MOCK_BIN/wslpath"

    if TEST_KERNEL=generic run_wezterm_sync --dest "$dest" --yes; then
        fail "sync ran outside WSL"
    fi
    assert_contains "$OUTPUT" "this command must be run in WSL"
    [ ! -e "$WIN_HOME/.config" ] || fail "non-WSL sync changed Windows files"

    run_wezterm_sync --dry-run </dev/null
    assert_contains "$OUTPUT" "Source: $REPO/.config/wezterm"
    assert_contains "$OUTPUT" "Destination: $dest"
    assert_contains "$OUTPUT" "Dry-run mode"
    [ ! -e "$WIN_HOME/.config" ] || fail "dry-run changed Windows files"
    printf '\n' | run_wezterm_sync
    assert_contains "$OUTPUT" "Cancelled"
    [ ! -e "$WIN_HOME/.config" ] || fail "declining confirmation changed Windows files"
    printf 'yes\n' | run_wezterm_sync
    assert_contains "$OUTPUT" "Copy WezTerm settings? [y/N]"
    cmp -s "$dest/wezterm.lua" "$REPO/.config/wezterm/wezterm.lua" || fail "config was not copied"
    [ ! -L "$dest/wezterm.lua" ] || fail "Windows config was linked instead of copied"
    assert_file "$dest/modules/.local.lua"

    printf 'local\n' > "$dest/local.lua"
    printf 'updated\n' > "$REPO/.config/wezterm/wezterm.lua"
    run_wezterm_sync --dry-run
    assert_contains "$OUTPUT" "Back up: $dest"
    assert_contains "$dest/wezterm.lua" "initial"
    [ ! -e "$HOME_DIR/.dotbackup" ] || fail "dry-run created a backup"
    printf '#!/bin/sh\nexit 2\n' > "$MOCK_BIN/wslpath"
    chmod +x "$MOCK_BIN/wslpath"
    if run_wezterm_sync --yes; then
        fail "sync continued after failed Windows path conversion"
    fi
    assert_contains "$OUTPUT" "Pass --dest"
    run_wezterm_sync --dest "$dest" --yes </dev/null
    assert_contains "$dest/wezterm.lua" "updated"
    assert_contains "$dest/local.lua" "local"
    backup=$(find "$HOME_DIR/.dotbackup" -type f -name wezterm.lua)
    assert_contains "$backup" "initial"
    assert_contains "${backup%/*}/local.lua" "local"
    run_wezterm_sync --dest "$dest" --yes
    assert_contains "$OUTPUT" "Already up to date. Nothing to do."
    [ "$(find "$HOME_DIR/.dotbackup" -type f -name wezterm.lua)" = "$backup" ] ||
        fail "rerun created another backup"

    ln -s "$dest/local.lua" "$dest/modules/conflict.lua"
    printf 'managed\n' > "$REPO/.config/wezterm/modules/conflict.lua"
    printf 'newer\n' > "$REPO/.config/wezterm/wezterm.lua"
    if run_wezterm_sync --dest "$dest" --yes; then
        fail "sync accepted a symlink at a managed destination"
    fi
    assert_contains "$OUTPUT" "destination contains a symlink"
    assert_contains "$dest/wezterm.lua" "updated"
    assert_contains "$dest/local.lua" "local"

    mv "$dest/modules/conflict.lua" "$dest/modules/local-link.lua"
    printf '#!/bin/sh\n[ "$1" != -a ] || exit 2\nexec "%s" "$@"\n' "$SYSTEM_BIN/cp" > "$MOCK_BIN/cp"
    chmod +x "$MOCK_BIN/cp"
    if run_wezterm_sync --dest "$dest" --yes; then
        fail "sync continued after failed backup"
    fi
    assert_contains "$OUTPUT" "backup failed"
    assert_contains "$dest/wezterm.lua" "updated"
    [ ! -e "$dest/modules/conflict.lua" ] || fail "failed backup allowed a new file"
    printf 'ok - WSL WezTerm sync resolves paths, previews, confirms, backs up and preserves local files\n'
}

run_herdr_wt() {
    (
        cd "$REPO"
        export HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN"
        export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
        export HERDR_WT_ROOT="$CASE_ROOT/work trees" HERDR_WT_FIXTURE="$CASE_ROOT"
        unset HERDR_APP
        "$HOME_DIR/.bin/herdr-wt" "$@"
    ) > "$OUTPUT" 2>&1
}

test_herdr_wt() {
    local worktree worktree_parent app_log hc_log report status live_terminals
    # Pin the parent context for each invocation regardless of the test runner.
    local HC_TERMINAL_ID
    export HC_TERMINAL_ID=
    setup_case
    app_log="$CASE_ROOT/app.log"
    hc_log="$CASE_ROOT/hc.log"
    worktree_parent="$(cd -P "$CASE_ROOT" && pwd -P)/work trees/repo"
    worktree="$worktree_parent/feat-login"
    report='Report with hc send t9 when done or stuck.'

    (
        export HOME="$HOME_DIR" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
        git -C "$REPO" init -q -b main
        git -C "$REPO" -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m initial
    )
    run_installer --skip-tools
    [ -L "$HOME_DIR/.bin/herdr-wt" ] || fail 'herdr-wt was not linked'
    cp "$TEST_JQ" "$MOCK_BIN/jq"

    cat > "$MOCK_BIN/herdr-app" <<'EOF'
#!/bin/sh
fixture=$HERDR_WT_FIXTURE
printf '[%s]' "$@" >> "$fixture/app.log"
printf '\n' >> "$fixture/app.log"
[ "${HERDR_TEST_WINDOW:-open}" = open ] || exit 1
case "$1 ${2:-}" in
    'ls ')
        if [ -f "$fixture/spaces.json" ]; then
            cat "$fixture/spaces.json"
        else
            printf '%s\n' '{"spaces":[],"recent":[]}'
        fi
        ;;
    'do space.new')
        jq -e '.focus == false and (.folder | startswith("/"))' >/dev/null <<EOF_JSON
$3
EOF_JSON
        [ "$?" -eq 0 ] || exit 1
        printf '%s\n' "$3" | jq -c '{spaces:[{id:"sp-test",name:.name,folder:.folder}]}' > "$fixture/spaces.json"
        printf '%s\n' '{"space":"sp-test","tab":"tb-test","terminal":"t10"}'
        ;;
    'do space.select') [ "$3" = '{"id":"sp-test"}' ] ;;
    'do space.close')
        [ "$3" = '{"id":"sp-test","confirmed":true}' ] || exit 1
        printf '%s\n' '{"spaces":[]}' > "$fixture/spaces.json"
        ;;
    *) exit 1 ;;
esac
EOF
    cat > "$MOCK_BIN/hc" <<'EOF'
#!/bin/sh
printf '[%s]' "$@" >> "$HERDR_WT_FIXTURE/hc.log"
printf '\n' >> "$HERDR_WT_FIXTURE/hc.log"
case "$1" in
    run) printf '%s\n' '{"address":"t11","state":"live"}' ;;
    ls) printf '%s\n' "${HERDR_TEST_TERMINALS:-[]}" ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$MOCK_BIN/herdr-app" "$MOCK_BIN/hc"

    HC_TERMINAL_ID=t9 run_herdr_wt new feat/login --base main --agent codex --task 'Implement login'
    [ -d "$worktree" ] || fail 'new did not create the slash branch at the slug path'
    assert_contains "$OUTPUT" 'Space: sp-test'
    assert_contains "$OUTPUT" 'Terminal: t11'
    assert_contains "$app_log" '[do][space.new]'
    assert_contains "$hc_log" "[run][--bg][--name][wt-feat-login][--cwd][$worktree][--label][herdr.space=sp-test][--][codex][--no-daemon][Implement login $report]"

    run_herdr_wt ls
    assert_contains "$OUTPUT" "$(printf 'feat/login\t%s\tfeat/login\tsp-test' "$worktree")"
    run_herdr_wt open feat/login
    assert_contains "$app_log" '[do][space.select][{"id":"sp-test"}]'

    status=0
    run_herdr_wt rm main --force || status=$?
    [ "$status" -eq 1 ] || fail 'rm must refuse the main worktree'
    assert_contains "$OUTPUT" 'refusing to remove the main worktree'

    run_herdr_wt rm feat/login
    assert_contains "$app_log" '[do][space.close][{"id":"sp-test","confirmed":true}]'
    [ "$(tail -n 1 "$app_log")" = '[ls]' ] || fail 'rm did not check whether the space closed'
    [ ! -e "$worktree" ] || fail 'rm left the linked worktree'
    git -C "$REPO" show-ref --verify --quiet refs/heads/feat/login || fail 'rm deleted the branch'

    : > "$app_log"
    : > "$hc_log"
    HERDR_TEST_WINDOW=closed run_herdr_wt new feat/login --agent 'claude --test-flag' --task 'No parent'
    [ -d "$worktree" ] || fail 'new with no app window did not reuse the branch'
    [ "$(cat "$app_log")" = '[ls]' ] || fail 'new tried to create a space with no window'
    [ "$(cat "$hc_log")" = "[run][--bg][--name][wt-feat-login][--cwd][$worktree][--][claude][--test-flag][No parent]" ] ||
        fail 'an agent without a parent received unexpected arguments'
    HERDR_TEST_WINDOW=closed run_herdr_wt open feat/login
    assert_contains "$OUTPUT" "$worktree"
    run_herdr_wt open feat/login
    assert_contains "$OUTPUT" 'Space: sp-test'

    : > "$app_log"
    : > "$hc_log"
    HC_TERMINAL_ID=t9 run_herdr_wt new feat/detached --agent claude --task 'Detached task' \
        --name detached-agent --detach --no-space
    [ ! -s "$app_log" ] || fail '--no-space contacted the app'
    [ "$(cat "$hc_log")" = "[run][--bg][--name][detached-agent][--cwd][$worktree_parent/feat-detached][--outlive-parent][--][claude][Detached task]" ] ||
        fail 'a detached agent received unexpected arguments'

    live_terminals=$("$TEST_JQ" -nc --arg cwd "$worktree/subdir" \
        '[{address:"t12",cwd:$cwd,state:"live"}]')
    status=0
    HERDR_TEST_TERMINALS="$live_terminals" run_herdr_wt rm feat/login || status=$?
    [ "$status" -eq 1 ] && [ -d "$worktree" ] || fail 'rm did not protect live terminals'
    assert_contains "$OUTPUT" 'live terminals are using'
    HERDR_TEST_TERMINALS="$live_terminals" run_herdr_wt rm feat/login --force
    [ ! -e "$worktree" ] || fail 'rm --force left the linked worktree'

    : > "$hc_log"
    HC_TERMINAL_ID=t9 run_herdr_wt new feat/no-task --agent claude --no-space
    [ "$(cat "$hc_log")" = "[run][--bg][--name][wt-feat-no-task][--cwd][$worktree_parent/feat-no-task][--][claude]" ] ||
        fail 'an agent without a task received a first message'

    mv "$MOCK_BIN/hc" "$MOCK_BIN/hc.disabled"
    status=0
    run_herdr_wt new missing-hc --agent codex || status=$?
    [ "$status" -eq 1 ] || fail 'new accepted --agent without hc'
    assert_contains "$OUTPUT" '--agent requires hc'
    [ ! -e "$CASE_ROOT/work trees/repo/missing-hc" ] || fail 'new changed the worktree with hc missing'
    printf 'ok - herdr-wt links and manages worktrees, app spaces and child agents\n'
}

test_path_sh
test_nix_path_and_certificates
test_shell_starship_startup
test_legacy_migration
test_mise_migration
test_nix_bootstrap_modes
test_nix_profile_updates
test_legacy_nix_commands
test_agent_settings
test_tools_install_and_rerun
test_antigravity_keeps_shell_profiles
test_vite_plus_install_and_rerun
test_cf_install_and_update
test_cf_failure_continues
test_tools_dry_run_and_skip
test_herdr_core_opt_in
test_tool_failures
test_tool_interrupt_cleans_up installer
test_tool_interrupt_cleans_up build
test_agent_skills
test_herdr_app_wsl
test_herdr_app_unix
test_wsl_mtu_install
test_wsl_mtu_script
test_wezterm_install_hint
test_herdr_wt
test_git_pager
test_delta_lab
test_git_conflict_style
# The WSL command uses Linux utilities and is exercised on the Linux CI runners.
if [ "$(uname -s)" = Linux ]; then
    test_wezterm_windows_sync
fi
