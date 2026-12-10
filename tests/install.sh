#!/usr/bin/env bash
set -euo pipefail
DOTDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-install-test.XXXXXX")
trap 'rm -rf "$TEST_ROOT"' EXIT HUP INT TERM
CASE_NUMBER=0

# Keep every tool's files under the test HOME. GitHub's Ubuntu runners set
# XDG_CONFIG_HOME, which would make the installer look for gh's hosts.yml
# outside the test HOME.
unset XDG_CONFIG_HOME XDG_DATA_HOME GH_CONFIG_DIR MISE_DATA_DIR PNPM_HOME ZDOTDIR
TEST_JQ=$(command -v jq || true)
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
        case "$name" in gh | go | jq | mise | claude | codex | agy | nvim | starship | vp | node | npx | cf | pnpm) continue ;; esac
        [ -x "$system_command" ] && [ ! -e "$SYSTEM_BIN/$name" ] || continue
        ln -s "$system_command" "$SYSTEM_BIN/$name"
    done
done
unset system_dir system_command name

fail() {
    printf 'not ok - %s\n' "$*" >&2
    if [ -n "${OUTPUT:-}" ] && [ -f "$OUTPUT" ]; then cat "$OUTPUT" >&2; fi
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
    cp "$DOTDIR/.bin/wezterm-sync-windows" "$REPO/.bin/wezterm-sync-windows"
    cp "$DOTDIR/.bin/nvim-versions.tsv" "$REPO/.bin/nvim-versions.tsv"
    cp -R "$DOTDIR/.bin/install.d" "$REPO/.bin/install.d"
    mkdir -p "$CASE_ROOT/tmp"
    mkdir -p "$REPO/.config/shell" "$REPO/.config/nvim" "$REPO/.config/wezterm" \
        "$REPO/.config/herdr" "$REPO/.config/gh" "$REPO/.config/mise"
    cat > "$REPO/.config/shell/path.sh" <<'EOF'
PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
PATH="$HOME/.local/bin:$HOME/.bin:$PNPM_HOME/bin:$PNPM_HOME:${TEST_BIN}:${TEST_SYSTEM_BIN}"
export PATH PNPM_HOME
EOF
    : > "$REPO/.config/nvim/init.lua"
    : > "$REPO/.config/wezterm/wezterm.lua"
    : > "$REPO/.config/herdr/config.toml"
    : > "$REPO/.config/gh/config.yml"
    cp "$DOTDIR/.config/mise/global.toml" "$REPO/.config/mise/global.toml"
    cp "$DOTDIR/.config/starship.toml" "$REPO/.config/starship.toml"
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
    write_fake_mise
    write_fake_npx
    cp "$MOCK_BIN/fake-npx" "$MOCK_BIN/npx"
    export TEST_BIN="$MOCK_BIN" TEST_OS=Linux TEST_ARCH=x86_64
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
    https://mise.run) tool=mise ;;
    https://claude.ai/install.sh) tool=claude ;;
    https://chatgpt.com/codex/install.sh) tool=codex ;;
    https://antigravity.google/cli/install.sh) tool=antigravity ;;
    https://vite.plus) tool=vite-plus ;;
    *) exit 22 ;;
esac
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
printf '$tool args=%s noninteractive=%s path=%s dir=%s\\n' "\$*" \\
    "\${CODEX_NON_INTERACTIVE:-}" "\${MISE_INSTALL_PATH:-}" "\${CODEX_INSTALL_DIR:-}" \\
    >> "\$HOME/installers.log"
[ -z "\${FAKE_INSTALLER_SLEEP:-}" ] || exec sleep "\$FAKE_INSTALLER_SLEEP"
[ -z "\${FAKE_INSTALLER_FAIL:-}" ] || exit 3
[ -z "\${FAKE_INSTALLER_NO_BIN:-}" ] || exit 0
mkdir -p "\$HOME/.local/bin"
if [ "$tool" = mise ]; then cp "\$TEST_BIN/fake-mise" "\$HOME/.local/bin/mise"; exit 0; fi
printf '#!/bin/sh\\necho $tool\\n' > "\$HOME/.local/bin/$tool"
chmod +x "\$HOME/.local/bin/$tool"
SCRIPT
EOF
    chmod +x "$MOCK_BIN/curl"
}

# Offline stand-in for mise. Install and which use the same data directory.
write_fake_mise() {
    cat > "$MOCK_BIN/fake-mise" <<'EOF'
#!/bin/sh
installs="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/installs"
tool=${2:-}
executable="$installs/$tool/bin/$tool"
case "$1" in
    --version) printf 'mise\n' ;;
    -C)
        [ "$2" = "$HOME" ] || exit 7
        shift 2
        if [ "$*" = 'install node pnpm' ]; then
            exec "$0" "$@"
        fi
        [ "${MISE_ACTIVATE_AGGRESSIVE:-}" = 1 ] &&
            [ "$1 $2 $3 $4" = 'exec node pnpm --' ] &&
            [ -x "$installs/node/bin/node" ] || exit 7
        shift 4
        if [ "$1" = "$PNPM_HOME/bin/cf" ] && [ "$2" = '--version' ]; then
            printf '%s\n' "$*" >> "$HOME/cf-check.log"
            exec "$@"
        fi
        [ "$#" -eq 7 ] && [ "$1" = pnpm ] &&
            [ "$2" = "--config.global-bin-dir=$PNPM_HOME/bin" ] &&
            [ "$3 $4 $5 $6 $7" = '--config.engine-strict=true --config.minimum-release-age-exclude=cf add --global cf@latest' ] || exit 7
        if read -r input; then exit 7; fi
        printf '%s\n' "$*" >> "$HOME/pnpm.log"
        [ -z "${FAKE_PNPM_FAIL:-}" ] || exit 8
        mkdir -p "$PNPM_HOME/bin"
        printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "${FAKE_CF_LATEST:-1.0.0}" > "$PNPM_HOME/bin/cf"
        chmod +x "$PNPM_HOME/bin/cf"
        ;;
    install)
        printf 'mise %s\n' "$*" >> "$HOME/mise.log"
        [ -z "${FAKE_MISE_FAIL:-}" ] || exit 4
        [ -z "${FAKE_MISE_NO_BIN:-}" ] || exit 0
        mkdir -p "$(dirname "$executable")"
        if [ "$tool" = starship ]; then
            cat > "$executable" <<'SCRIPT'
#!/bin/sh
case "$1" in
    --version) echo starship ;;
    init)
        [ -f "$HOME/.config/starship.toml" ] || exit 1
        printf '%s\n' "$2" >> "$HOME/starship-init.log"
        ;;
esac
SCRIPT
        elif [ "$tool" = go ]; then
            printf '#!/bin/sh\n[ "$1" = version ]\n' > "$executable"
        elif [ "$tool" = node ]; then
            printf '#!/bin/sh\necho node\n' > "$executable"
            mkdir -p "$installs/npx/bin"
            cp "$TEST_BIN/fake-npx" "$installs/npx/bin/npx"
        elif [ "$tool" = jq ]; then
            [ -z "${FAKE_MISE_JQ_FAIL:-}" ] || exit 4
            grep -Eq '^jq = "[0-9]+\.[0-9]+\.[0-9]+"$' "$HOME/.config/mise/config.toml" || exit 5
            # macOS ships /usr/bin/jq read-only, so replace rather than overwrite.
            rm -f "$executable"
            cp "$TEST_JQ" "$executable" || exit 6
        else
            printf '#!/bin/sh\necho gh\n' > "$executable"
        fi
        chmod +x "$executable"
        ;;
    which) [ -x "$executable" ] || exit 1; printf '%s\n' "$executable" ;;
    activate)
        printf 'export PATH="%s/starship/bin:$PATH"\n' "$installs"
        ;;
esac
EOF
    chmod +x "$MOCK_BIN/fake-mise"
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

make_payload() {
    local package=$1 variant=${2:-regular} payload="$CASE_ROOT/payload" digest name
    rm -rf "$payload"
    mkdir -p "$payload/$package/bin" "$payload/$package/share/nvim/runtime/doc"
    cat > "$payload/$package/bin/nvim" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then printf 'NVIM v0.12.5\n'; exit 0; fi
if [ -n "${FAKE_NVIM_FAIL:-}" ]; then exit 1; fi
exit 0
EOF
    chmod +x "$payload/$package/bin/nvim"
    : > "$payload/$package/share/nvim/runtime/doc/options.txt"
    case "$variant" in
        extra) mkdir -p "$payload/other-app"; : > "$payload/other-app/state" ;;
        symlink) ln -s /tmp/outside "$payload/$package/bin/outside" ;;
    esac
    ARCHIVE="$CASE_ROOT/$package.tar.gz"
    if [ "$variant" = extra ]; then
        tar -czf "$ARCHIVE" -C "$payload" "$package" other-app
    else
        tar -czf "$ARCHIVE" -C "$payload" "$package"
    fi
    digest=$(shasum -a 256 "$ARCHIVE" 2>/dev/null | awk '{ print $1 }') ||
        digest=$(sha256sum "$ARCHIVE" | awk '{ print $1 }')
    : > "$REPO/.bin/nvim-versions.tsv"
    for name in nvim-macos-arm64 nvim-macos-x86_64 nvim-linux-arm64 nvim-linux-x86_64; do
        printf 'v0.12.5\t%s\t%s\n' "$name" "$digest" >> "$REPO/.bin/nvim-versions.tsv"
    done
}

run_installer() {
    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" \
        TEST_BIN="$MOCK_BIN" TEST_SYSTEM_BIN="$SYSTEM_BIN" TEST_OS="$TEST_OS" TEST_ARCH="$TEST_ARCH" \
        NVIM_ARCHIVE="${NVIM_ARCHIVE:-}" TMPDIR="$CASE_ROOT/tmp" \
        "$REPO/.bin/install.sh" "$@" > "$OUTPUT" 2>&1
}
expect_failure() { if run_installer "$@"; then fail "expected installer failure: $*"; fi; }
assert_clean_staging() {
    if find "$HOME_DIR/.local/opt" -name '.nvim-install.*' -print 2>/dev/null | grep . >/dev/null; then
        fail "Neovim staging directory was left behind"
    fi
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
        actual=$(HOME="$home" HOMEBREW_PREFIX="$brew" PATH="/usr/bin:/bin:$brew/bin" \
            "$(command -v "$shell")" -c 'set -u; . "$1"; . "$1"; printf "%s\n" "$PATH"' \
            "$shell" "$DOTDIR/.config/shell/path.sh")
        expected="$home/.local/bin:$home/.bin:$home/.local/share/mise/shims:$home/.local/share/pnpm/bin:$home/.local/share/pnpm:$gnubin:$brew/bin:$brew/sbin"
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
    printf 'ok - path.sh prioritizes Homebrew and GNU make and stays idempotent\n'
}

test_legacy_migration() {
    setup_case
    make_payload nvim-linux-x86_64
    printf 'shell state\n' > "$REPO/.config/shell/extra.conf"
    printf 'hidden state\n' > "$REPO/.config/shell/.private"
    printf 'mise state\n' > "$REPO/.config/mise/other.toml"
    printf 'herdr state\n' > "$REPO/.config/herdr/other.toml"
    printf 'auth state\n' > "$REPO/.config/gh/hosts.yml"
    ln -s "$REPO/.config" "$HOME_DIR/.config"
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    assert_file "$REPO/.config/shell/path.sh"
    assert_file "$REPO/.config/mise/global.toml"
    assert_file "$REPO/.config/herdr/config.toml"
    assert_file "$HOME_DIR/.config/shell/extra.conf"
    assert_file "$HOME_DIR/.config/shell/.private"
    assert_file "$HOME_DIR/.config/mise/other.toml"
    assert_file "$HOME_DIR/.config/herdr/other.toml"
    assert_file "$HOME_DIR/.config/gh/hosts.yml"
    [ -L "$HOME_DIR/.config/shell/path.sh" ] || fail "managed path was not linked"
    printf 'ok - legacy .config migration preserves managed files and moves unmanaged state\n'
}

test_install_and_rerun() {
    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    [ -x "$HOME_DIR/.local/opt/nvim-linux-x86_64/bin/nvim" ] || fail "Neovim was not installed"
    [ -L "$HOME_DIR/.local/bin/nvim" ] || fail "Neovim link was not created"
    assert_file "$HOME_DIR/.local/opt/nvim-linux-x86_64/share/nvim/runtime/doc/options.txt"
    assert_clean_staging
    run_installer
    assert_contains "$OUTPUT" "Neovim is available and compatible"
    printf 'ok - verified Neovim installation can be reused on rerun\n'
}

test_agent_settings() {
    setup_case
    make_payload nvim-linux-x86_64
    mkdir -p "$HOME_DIR/.codex"
    printf '[projects."/existing"]\ntrust_level = "trusted"\n' > "$HOME_DIR/.codex/config.toml"
    WSL_DISTRO_NAME=Ubuntu NVIM_ARCHIVE="$ARCHIVE" run_installer --dry-run --skip-tools
    assert_contains "$OUTPUT" "Apply writable config: $HOME_DIR/.claude/settings.json"
    assert_contains "$OUTPUT" "WSL voice input requires WSLg"
    [ ! -e "$HOME_DIR/.claude" ] || fail "dry run created the Claude config directory"

    NVIM_ARCHIVE="$ARCHIVE" run_installer --skip-tools
    cmp "$REPO/.claude/settings.json" "$HOME_DIR/.claude/settings.json"
    [ ! -L "$HOME_DIR/.claude/settings.json" ] || fail "Claude settings must be writable locally"
    for config in .claude/keybindings.json .claude/statusline.sh; do
        [ -L "$HOME_DIR/$config" ] || fail "expected an individual link for $config"
    done
    cmp "$REPO/.codex/dotfiles.config.toml" "$HOME_DIR/.codex/dotfiles.config.toml"
    [ ! -L "$HOME_DIR/.codex/dotfiles.config.toml" ] || fail "Codex profile must be writable locally"
    assert_contains "$HOME_DIR/.codex/config.toml" 'trust_level = "trusted"'

    if [ -n "$TEST_JQ" ]; then
        ln -s "$TEST_JQ" "$MOCK_BIN/jq"
        printf '{"language":"English","theme":"light","model":"sonnet","env":{"KEEP":"yes"},"statusLine":{"command":"before"}}\n' \
            > "$HOME_DIR/.claude/settings.json"
        printf 'history\n' > "$HOME_DIR/.claude/history.jsonl"
        run_installer --dry-run --skip-tools
        assert_contains "$OUTPUT" "Merge Claude Code defaults"
        assert_contains "$HOME_DIR/.claude/settings.json" '"command":"before"'
        run_installer --skip-tools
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
    fi
    printf 'ok - Claude Code settings and Codex profile install without replacing app state\n'
}

test_reject_bad_archives() {
    setup_case
    make_payload nvim-linux-x86_64
    printf 'changed archive\n' >> "$ARCHIVE"
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    expect_failure
    assert_contains "$OUTPUT" "SHA-256 mismatch"
    [ ! -e "$HOME_DIR/.local/opt/nvim-linux-x86_64" ] || fail "checksum failure wrote final files"
    unset NVIM_ARCHIVE

    make_payload nvim-linux-x86_64 extra
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    expect_failure
    assert_contains "$OUTPUT" "unexpected path in Neovim archive"
    make_payload nvim-linux-x86_64 symlink
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    expect_failure
    assert_contains "$OUTPUT" "links and special files"
    [ ! -e "$HOME_DIR/.local/opt/nvim-linux-x86_64" ] || fail "rejected archive wrote final files"
    unset NVIM_ARCHIVE
    assert_clean_staging
    printf 'ok - checksum mismatches, unrelated paths, and links are rejected\n'
}

test_failed_extract_can_retry() {
    local real_tar broken_tar
    setup_case
    make_payload nvim-linux-x86_64
    real_tar=$(command -v tar)
    broken_tar="$MOCK_BIN/tar"
    cat > "$broken_tar" <<EOF
#!/bin/sh
if [ "\$1" = "-xzf" ]; then
    while [ "\$#" -gt 0 ]; do
        if [ "\$1" = "-C" ]; then
            mkdir -p "\$2/nvim-linux-x86_64/bin"
            : > "\$2/nvim-linux-x86_64/bin/partial"
            exit 9
        fi
        shift
    done
fi
exec "$real_tar" "\$@"
EOF
    chmod +x "$broken_tar"
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    expect_failure
    assert_contains "$OUTPUT" "archive extraction failed"
    [ ! -e "$HOME_DIR/.local/opt/nvim-linux-x86_64" ] || fail "failed extraction wrote final files"
    assert_clean_staging
    rm "$broken_tar"
    run_installer
    [ -x "$HOME_DIR/.local/opt/nvim-linux-x86_64/bin/nvim" ] || fail "retry after failure failed"
    unset NVIM_ARCHIVE
    printf 'ok - failed extraction cleans staging and retry succeeds\n'
}

test_invalid_existing_and_partial() {
    setup_case
    cat > "$MOCK_BIN/nvim" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then exit 126; fi
exit 0
EOF
    chmod +x "$MOCK_BIN/nvim"
    expect_failure
    assert_contains "$OUTPUT" "Neovim cannot start"
    cat > "$MOCK_BIN/nvim" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then printf 'NVIM v0.10.0\n'; exit 0; fi
exit 0
EOF
    chmod +x "$MOCK_BIN/nvim"
    expect_failure
    assert_contains "$OUTPUT" "Neovim 0.11 or newer is required"
    cat > "$MOCK_BIN/nvim" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then printf 'NVIM v0.12.5\n'; exit 0; fi
exit 1
EOF
    expect_failure
    assert_contains "$OUTPUT" "API or runtime check failed"
    rm "$MOCK_BIN/nvim"
    mkdir -p "$HOME_DIR/.local/opt/nvim-linux-x86_64/lib"
    printf 'preserve me\n' > "$HOME_DIR/.local/opt/nvim-linux-x86_64/lib/state"
    expect_failure
    assert_contains "$OUTPUT" "incomplete Neovim installation"
    assert_contains "$HOME_DIR/.local/opt/nvim-linux-x86_64/lib/state" "preserve me"
    expect_failure --nvim-version v0.12.6
    assert_contains "$OUTPUT" "unsupported Neovim version"
    printf 'ok - old, broken, and partial Neovim installations fail safely\n'
}

test_dry_run_and_platforms() {
    local item os arch package
    setup_case
    mkdir -p "$HOME_DIR/.local/bin"
    ln -s "$HOME_DIR/.local/opt/nvim-linux-x86_64/bin/nvim" "$HOME_DIR/.local/bin/nvim"
    run_installer --dry-run
    if grep -F "Back up: $HOME_DIR/.local/bin/nvim" "$OUTPUT" >/dev/null; then
        fail "dry-run planned to back up a link to the future Neovim destination"
    fi
    assert_contains "$OUTPUT" "Already linked: $HOME_DIR/.local/bin/nvim"
    [ -L "$HOME_DIR/.local/bin/nvim" ] || fail "dry-run changed the planned Neovim link"
    [ ! -e "$HOME_DIR/.local/opt" ] || fail "dry-run created install directory"
    printf 'ok - dry-run recognizes a link to the planned Neovim path\n'

    setup_case
    mkdir -p "$HOME_DIR/.local/bin"
    ln -s "$HOME_DIR/missing-nvim" "$HOME_DIR/.local/bin/nvim"
    run_installer --dry-run
    assert_contains "$OUTPUT" "Back up: $HOME_DIR/.local/bin/nvim"
    assert_contains "$OUTPUT" "Download Neovim v0.12.5"
    [ -L "$HOME_DIR/.local/bin/nvim" ] || fail "dry-run changed the existing link"
    [ ! -e "$HOME_DIR/.local/opt" ] || fail "dry-run created install directory"
    printf 'ok - dry-run reports link backup without changing files\n'

    for item in 'Darwin arm64 nvim-macos-arm64' 'Darwin x86_64 nvim-macos-x86_64' \
        'Linux aarch64 nvim-linux-arm64' 'Linux x86_64 nvim-linux-x86_64'; do
        set -- $item
        os=$1
        arch=$2
        package=$3
        setup_case
        TEST_OS=$os TEST_ARCH=$arch run_installer --dry-run
        assert_contains "$OUTPUT" "$package"
    done
    printf 'ok - all supported OS and CPU combinations select the intended release\n'
}

assert_clean_tool_staging() {
    if find "$CASE_ROOT/tmp" -name 'dotfiles-*' -print | grep . >/dev/null; then
        fail "tool installer staging directory was left behind"
    fi
}

test_tools_install_and_rerun() {
    local tool
    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    for tool in mise claude codex; do
        [ -x "$HOME_DIR/.local/bin/$tool" ] || fail "$tool was not installed"
        assert_contains "$OUTPUT" "$tool is available: $HOME_DIR/.local/bin/$tool"
    done
    assert_contains "$HOME_DIR/installers.log" "mise args= noninteractive= path=$HOME_DIR/.local/bin/mise dir="
    assert_contains "$HOME_DIR/installers.log" "claude args=stable noninteractive= path= dir="
    assert_contains "$HOME_DIR/installers.log" "codex args= noninteractive=1 path= dir=$HOME_DIR/.local/bin"
    assert_contains "$HOME_DIR/mise.log" "mise install gh"
    assert_contains "$OUTPUT" "gh is available: $HOME_DIR/.local/share/mise/installs/gh/bin/gh"
    assert_contains "$OUTPUT" "Next: sign in to GitHub with gh"
    assert_clean_tool_staging
    : > "$HOME_DIR/curl.log"
    : > "$HOME_DIR/mise.log"
    mkdir -p "$HOME_DIR/.config/gh"
    printf 'github.com:\n' > "$HOME_DIR/.config/gh/hosts.yml"
    run_installer
    for tool in mise claude codex; do
        assert_contains "$OUTPUT" "$tool is already available"
    done
    [ ! -s "$HOME_DIR/curl.log" ] || fail "rerun downloaded an installer again"
    assert_contains "$HOME_DIR/mise.log" "mise install gh"
    if grep -F "gh auth login" "$OUTPUT" >/dev/null; then
        fail "sign-in steps were shown although gh is already signed in"
    fi
    printf 'ok - mise, gh, Claude Code and Codex are installed once and reused on rerun\n'
}

test_antigravity_keeps_shell_profiles() {
    setup_case
    make_payload nvim-linux-x86_64
    ZDOTDIR="$HOME_DIR" XDG_CONFIG_HOME="$HOME_DIR/.config" \
        NVIM_ARCHIVE="$ARCHIVE" run_installer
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
    make_payload nvim-linux-x86_64
    executable="$HOME_DIR/.local/share/vite-plus/bin/vp"
    VP_HOME="$CASE_ROOT/elsewhere" NVIM_ARCHIVE="$ARCHIVE" run_installer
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
    make_payload nvim-linux-x86_64
    pnpm_home="$HOME_DIR/custom pnpm"
    bin_dir="$pnpm_home/bin"
    PNPM_HOME="$pnpm_home" NVIM_ARCHIVE="$ARCHIVE" run_installer <<<"installer stdin"
    assert_contains "$HOME_DIR/mise.log" "mise install node pnpm"
    assert_contains "$HOME_DIR/cf-check.log" "$bin_dir/cf --version"
    assert_contains "$OUTPUT" "cf is available: $bin_dir/cf"
    [ "$("$bin_dir/cf" --version)" = 1.0.0 ] || fail "cf was not installed"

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
    make_payload nvim-linux-x86_64
    FAKE_PNPM_FAIL=1 NVIM_ARCHIVE="$ARCHIVE" run_installer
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

test_gh_external_and_failures() {
    setup_case
    make_payload nvim-linux-x86_64
    printf '#!/bin/sh\necho gh\n' > "$MOCK_BIN/gh"
    chmod +x "$MOCK_BIN/gh"
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    assert_contains "$OUTPUT" "gh is already available: $MOCK_BIN/gh"
    if grep -Fx 'mise install gh' "$HOME_DIR/mise.log" >/dev/null; then
        fail "mise installed gh although gh was already on PATH"
    fi
    printf 'ok - a gh on PATH from outside mise is reused\n'

    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    FAKE_MISE_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "mise could not install gh"
    FAKE_MISE_NO_BIN=1 expect_failure
    assert_contains "$OUTPUT" "mise installed gh but cannot locate it"
    run_installer
    assert_contains "$OUTPUT" "gh is available"
    unset NVIM_ARCHIVE
    printf 'ok - mise failures for gh stop safely and can be retried\n'
}

test_jq_install_and_merge() {
    local scenario settings

    [ -n "$TEST_JQ" ] && HOME="$TEST_ROOT" "$TEST_JQ" --version >/dev/null 2>&1 ||
        fail "a working jq is required as the test fixture for the mise download"
    for scenario in missing broken; do
        setup_case
        make_payload nvim-linux-x86_64
        mkdir -p "$HOME_DIR/.claude"
        settings="$HOME_DIR/.claude/settings.json"
        printf '{"language":"English","statusLine":{"command":"before"}}\n' > "$settings"

        if [ "$scenario" = broken ]; then
            cat > "$MOCK_BIN/jq" <<'EOF'
#!/bin/sh
[ "${MISE_NOT_FOUND_AUTO_INSTALL:-}" = false ] || touch "$HOME/jq-auto-install"
echo 'mise ERROR No version is set for shim: jq' >&2
exit 1
EOF
            chmod +x "$MOCK_BIN/jq"

            NVIM_ARCHIVE="$ARCHIVE" run_installer --dry-run
            assert_contains "$OUTPUT" "+ mise install jq"
            NVIM_ARCHIVE="$ARCHIVE" run_installer --skip-tools
            assert_contains "$OUTPUT" "warning: jq is unavailable"
            assert_contains "$settings" '"command":"before"'
            assert_contains "$OUTPUT" "Dotfiles installation completed"

            FAKE_MISE_JQ_FAIL=1 run_installer
            assert_contains "$OUTPUT" "warning: mise did not provide a working jq"
            assert_contains "$OUTPUT" "warning: jq is unavailable"
            assert_contains "$settings" '"command":"before"'
            assert_contains "$HOME_DIR/mise.log" "mise install starship"
            [ -x "$HOME_DIR/.local/share/mise/installs/starship/bin/starship" ] ||
                fail "Starship was not installed after jq failed"
            assert_contains "$OUTPUT" "Dotfiles installation completed"
        fi

        NVIM_ARCHIVE="$ARCHIVE" run_installer
        assert_contains "$HOME_DIR/mise.log" "mise install jq"
        assert_contains "$OUTPUT" "jq is available: $HOME_DIR/.local/share/mise/installs/jq/bin/jq"
        assert_contains "$HOME_DIR/mise.log" "mise install starship"
        assert_contains "$OUTPUT" "Dotfiles installation completed"
        HOME="$HOME_DIR" "$TEST_JQ" -e \
            '.language == "English" and (.statusLine.command | contains("statusline.sh"))' \
            "$settings" >/dev/null || fail "Claude settings were not merged with the installed jq"
        if [ "$scenario" = broken ]; then
            [ ! -e "$HOME_DIR/jq-auto-install" ] || fail "the jq probe triggered mise auto-install"
            assert_contains "$MOCK_BIN/jq" 'No version is set for shim: jq'
        fi
        printf 'ok - mise installs jq and merges Claude settings with jq %s on PATH\n' "$scenario"
    done

    ln -s "$TEST_JQ" "$HOME_DIR/.local/bin/jq"
    : > "$HOME_DIR/mise.log"
    run_installer
    assert_contains "$OUTPUT" "jq is already available: $HOME_DIR/.local/bin/jq"
    if grep -Fx 'mise install jq' "$HOME_DIR/mise.log" >/dev/null; then
        fail "mise installed jq although a working jq was already on PATH"
    fi
}

test_starship_install_and_shell_init() {
    local rc shell repo_path
    setup_case
    make_payload nvim-linux-x86_64
    for rc in .bashrc .zshrc; do
        cp "$DOTDIR/$rc" "$REPO/$rc"
    done
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    assert_contains "$HOME_DIR/mise.log" "mise install starship"
    repo_path=$(cd "$REPO" && pwd -P)
    [ "$(readlink "$HOME_DIR/.config/starship.toml")" = "$repo_path/.config/starship.toml" ] ||
        fail "Starship config does not point to the repository"
    for shell in bash zsh; do
        [ -x "$SYSTEM_BIN/$shell" ] || continue
        HOME="$HOME_DIR" ZDOTDIR="$HOME_DIR" TERM=dumb PATH="$SYSTEM_BIN" \
            TEST_BIN="$MOCK_BIN" TEST_SYSTEM_BIN="$SYSTEM_BIN" \
            "$SYSTEM_BIN/$shell" -ic 'starship --version' > "$OUTPUT" 2>&1 ||
            fail "$shell could not start Starship"
        assert_contains "$HOME_DIR/starship-init.log" "$shell"
    done
    printf 'ok - mise installs Starship and shell startup initializes it after activation\n'

    # Simulate a command already available via PATH on the next run.
    ln -s "$HOME_DIR/.local/share/mise/installs/starship/bin/starship" "$MOCK_BIN/starship"
    : > "$HOME_DIR/mise.log"
    run_installer
    assert_contains "$OUTPUT" "starship is already available: $MOCK_BIN/starship"
    if grep -Fx 'mise install starship' "$HOME_DIR/mise.log" >/dev/null; then
        fail "mise installed Starship although it was already on PATH"
    fi
    printf 'ok - a working Starship on PATH is reused\n'
}

test_go_install_and_external() {
    local executable
    setup_case
    make_payload nvim-linux-x86_64
    executable="$HOME_DIR/.local/share/mise/installs/go/bin/go"
    NVIM_ARCHIVE="$ARCHIVE" run_installer
    assert_contains "$HOME_DIR/.config/mise/config.toml" 'go = "latest"'
    assert_contains "$HOME_DIR/mise.log" "mise install go"
    assert_contains "$OUTPUT" "go is available: $executable"

    # A mise-managed go on PATH still goes through mise to pick up new releases.
    : > "$HOME_DIR/mise.log"
    SYSTEM_BIN="${executable%/*}:$SYSTEM_BIN" run_installer
    assert_contains "$HOME_DIR/mise.log" "mise install go"
    printf 'ok - mise installs the latest Go and is asked again on rerun\n'

    printf '#!/bin/sh\n[ "$1" = version ]\n' > "$MOCK_BIN/go"
    chmod +x "$MOCK_BIN/go"
    : > "$HOME_DIR/mise.log"
    run_installer
    assert_contains "$OUTPUT" "go is already available: $MOCK_BIN/go"
    if grep -Fx 'mise install go' "$HOME_DIR/mise.log" >/dev/null; then
        fail "mise installed Go although go was already on PATH"
    fi
    printf 'ok - a go on PATH from outside mise is reused\n'

    printf '#!/bin/sh\nexit 1\n' > "$MOCK_BIN/go"
    expect_failure
    assert_contains "$OUTPUT" "go is on PATH but cannot start: $MOCK_BIN/go"
    printf 'ok - a go that cannot start is reported instead of reused\n'
}

test_tools_dry_run_and_skip() {
    setup_case
    run_installer --dry-run
    assert_contains "$OUTPUT" "Install mise with the official installer: https://mise.run"
    assert_contains "$OUTPUT" "Install claude with the official installer: https://claude.ai/install.sh"
    assert_contains "$OUTPUT" "Install codex with the official installer: https://chatgpt.com/codex/install.sh"
    assert_contains "$OUTPUT" "Install antigravity with the official installer: https://antigravity.google/cli/install.sh"
    assert_contains "$OUTPUT" "+ mise install gh"
    assert_contains "$OUTPUT" "+ mise install jq"
    assert_contains "$OUTPUT" "+ mise install starship"
    assert_contains "$OUTPUT" "+ mise install go"
    assert_contains "$OUTPUT" "Install vite-plus with the official installer: https://vite.plus"
    assert_contains "$OUTPUT" "install node pnpm"
    assert_contains "$OUTPUT" "--config.minimum-release-age-exclude=cf add --global cf@latest"
    [ ! -e "$HOME_DIR/pnpm.log" ] || fail "dry-run ran pnpm"
    assert_contains "$OUTPUT" "Link: $HOME_DIR/.config/starship.toml"
    [ ! -e "$HOME_DIR/.config/starship.toml" ] || fail "dry-run linked the Starship config"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "dry-run downloaded a tool installer"
    printf 'ok - dry-run reports tool installers without downloading\n'

    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE" run_installer --skip-tools
    assert_contains "$OUTPUT" "Skip tool installation"
    [ ! -e "$HOME_DIR/curl.log" ] || fail "--skip-tools downloaded a tool installer"
    [ ! -e "$HOME_DIR/mise.log" ] || fail "--skip-tools ran mise"
    [ ! -e "$HOME_DIR/pnpm.log" ] || fail "--skip-tools ran pnpm"
    [ -L "$HOME_DIR/.config/starship.toml" ] || fail "--skip-tools did not link the Starship config"
    if grep -F "gh auth login" "$OUTPUT" >/dev/null; then
        fail "--skip-tools printed gh sign-in steps"
    fi
    printf 'ok - --skip-tools skips optional tools and still links the Starship config\n'
}

test_tool_failures() {
    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
    FAKE_CURL_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "cannot download the mise installer"
    assert_clean_tool_staging
    FAKE_INSTALLER_FAIL=1 expect_failure
    assert_contains "$OUTPUT" "the official mise installer failed"
    assert_clean_tool_staging
    FAKE_INSTALLER_NO_BIN=1 expect_failure
    assert_contains "$OUTPUT" "mise was not installed at $HOME_DIR/.local/bin/mise"
    assert_clean_tool_staging
    run_installer
    [ -x "$HOME_DIR/.local/bin/codex" ] || fail "retry after installer failure failed"
    unset NVIM_ARCHIVE
    printf 'ok - download and installer failures stop safely and can be retried\n'

    setup_case
    make_payload nvim-linux-x86_64
    printf '#!/bin/sh\nexit 1\n' > "$MOCK_BIN/claude"
    chmod +x "$MOCK_BIN/claude"
    NVIM_ARCHIVE="$ARCHIVE" expect_failure
    assert_contains "$OUTPUT" "claude is on PATH but cannot start: $MOCK_BIN/claude"
    printf 'ok - an existing command that cannot start is reported instead of reused\n'

    setup_case
    make_payload nvim-linux-x86_64
    CODEX_INSTALL_DIR="$CASE_ROOT/elsewhere" NVIM_ARCHIVE="$ARCHIVE" run_installer
    assert_contains "$HOME_DIR/installers.log" "codex args= noninteractive=1 path= dir=$HOME_DIR/.local/bin"
    printf 'ok - CODEX_INSTALL_DIR from the caller does not move Codex off PATH\n'
}

test_tool_interrupt_cleans_up() {
    local pid waited=0 status=0
    setup_case
    make_payload nvim-linux-x86_64
    HOME="$HOME_DIR" PATH="$MOCK_BIN:$SYSTEM_BIN" \
        TEST_BIN="$MOCK_BIN" TEST_SYSTEM_BIN="$SYSTEM_BIN" TEST_OS="$TEST_OS" TEST_ARCH="$TEST_ARCH" \
        NVIM_ARCHIVE="$ARCHIVE" TMPDIR="$CASE_ROOT/tmp" FAKE_INSTALLER_SLEEP=60 \
        "$REPO/.bin/install.sh" > "$OUTPUT" 2>&1 &
    pid=$!
    while [ ! -s "$HOME_DIR/installers.log" ]; do
        [ "$waited" -lt 100 ] || fail "fake installer did not start"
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
    assert_clean_tool_staging
    printf 'ok - TERM during an official installer exits promptly and cleans staging\n'
}

test_agent_skills() {
    local manifest
    setup_case
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE"; export NVIM_ARCHIVE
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

    rm "$MOCK_BIN/npx" "$HOME_DIR/npx.log"
    run_installer
    assert_contains "$HOME_DIR/mise.log" "mise install node"
    assert_contains "$HOME_DIR/npx.log" "add owner/two@v1.2.0"
    printf 'ok - Node.js comes from mise when npx is not on PATH\n'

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
    unset NVIM_ARCHIVE
    printf 'ok - a malformed or missing agent skills list stops the installer\n'

    setup_case
    run_installer --dry-run
    assert_contains "$OUTPUT" "Install agent skills from agent-skills.json"
    [ ! -e "$HOME_DIR/npx.log" ] || fail "dry-run ran the skills CLI"
    make_payload nvim-linux-x86_64
    NVIM_ARCHIVE="$ARCHIVE" run_installer --skip-tools
    [ ! -e "$HOME_DIR/npx.log" ] || fail "--skip-tools ran the skills CLI"
    printf 'ok - dry-run and --skip-tools do not install agent skills\n'
}

test_wezterm_install_hint() {
    setup_case
    run_installer --dry-run --skip-tools
    if grep -F "Copy WezTerm settings to Windows" "$OUTPUT" >/dev/null; then
        fail "non-WSL installer printed Windows sync instructions"
    fi
    make_payload nvim-linux-x86_64
    TEST_KERNEL=5.15.0-microsoft-standard-WSL2 NVIM_ARCHIVE="$ARCHIVE" run_installer --skip-tools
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

test_path_sh
test_legacy_migration
test_install_and_rerun
test_agent_settings
test_reject_bad_archives
test_failed_extract_can_retry
test_invalid_existing_and_partial
test_dry_run_and_platforms
test_tools_install_and_rerun
test_antigravity_keeps_shell_profiles
test_vite_plus_install_and_rerun
test_cf_install_and_update
test_cf_failure_continues
test_tools_dry_run_and_skip
test_gh_external_and_failures
test_jq_install_and_merge
test_starship_install_and_shell_init
test_go_install_and_external
test_tool_failures
test_tool_interrupt_cleans_up
test_agent_skills
test_wezterm_install_hint
# The WSL command uses Linux utilities and is exercised on the Linux CI runners.
if [ "$(uname -s)" = Linux ]; then
    test_wezterm_windows_sync
fi
