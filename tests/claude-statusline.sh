#!/usr/bin/env bash
set -euo pipefail

DOTDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
test_home=$(mktemp -d)
trap 'rm -rf "$test_home"' EXIT
export HOME="$test_home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
statusline="$DOTDIR/.claude/statusline.sh"
repo="$test_home/narrow-pane-example"
git init -q "$repo"
git -C "$repo" symbolic-ref HEAD refs/heads/feature-example

fixture=$(jq -n --arg repo "$repo" '{
    model: {display_name: "Claude Opus"},
    workspace: {current_dir: $repo},
    context_window: {used_percentage: 9.9, total_input_tokens: 12345, total_output_tokens: 678},
    rate_limits: {five_hour: {used_percentage: 30}, seven_day: {used_percentage: 90}},
    cost: {total_cost_usd: 0.125}
}')
plain() { sed $'s/\033\\[[0-9;]*m//g'; }

wide=$(COLUMNS=100 bash "$statusline" <<< "$fixture" | plain)
[[ "$wide" == *'Claude Opus | narrow-pane-example | feature-example'* ]]
[[ "$wide" == *'Context 9.9%  5h used 30%  7d used 90%'* ]]
[[ "$wide" == *'In 12345  Out 678  $0.125'* ]]

narrow=$(COLUMNS=20 bash "$statusline" <<< "$fixture" | plain)
for item in 'Ctx 9.9%' '5h 30%' '7d 90%' 'In 12345' 'Out 678' '$0.125'; do
    [[ "$narrow" == *"$item"* ]]
done
LC_ALL=C awk 'length > 16 { exit 1 }' <<< "$narrow"

thresholds=(0 9.9 10 29.9 30 49.9 50 69.9 70 89.9 90 100)
colors=(245 245 34 34 118 118 226 226 208 208 196 196)
for i in "${!thresholds[@]}"; do
    value=${thresholds[$i]}
    result=$(COLUMNS=80 bash "$statusline" <<< "{\"context_window\":{\"used_percentage\":$value}}")
    [[ "$result" == $'\033[38;5;'${colors[$i]}"mContext $value%"$'\033[0m' ]]
done

[[ -z $(bash "$statusline" <<< '{"context_window":null,"rate_limits":{"five_hour":{}}}') ]]
[[ -z $(bash "$statusline" <<< 'not JSON') ]]
mkdir "$HOME/bin"
ln -s "$(command -v cat)" "$HOME/bin/cat"
bash_path=$(command -v bash)
[[ $(PATH="$HOME/bin" "$bash_path" "$statusline" <<< "$fixture") == 'Status: install jq' ]]
cat > "$HOME/bin/jq" <<'EOF'
#!/bin/sh
[ "${MISE_NOT_FOUND_AUTO_INSTALL:-}" = false ] || : > "$HOME/jq-auto-install"
echo 'mise ERROR No version is set for shim: jq' >&2
exit 1
EOF
chmod +x "$HOME/bin/jq"
[[ $(PATH="$HOME/bin" "$bash_path" "$statusline" <<< "$fixture" 2>&1) == 'Status: install jq' ]]
[[ ! -e "$HOME/jq-auto-install" ]]
printf 'ok - Claude status line wraps, colors usage thresholds, and handles missing or broken jq\n'
