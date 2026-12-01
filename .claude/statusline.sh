#!/usr/bin/env bash

# Keep jq's mise shim from installing a tool during a statusline refresh.
export MISE_NOT_FOUND_AUTO_INSTALL=false

if ! jq --version >/dev/null 2>&1; then
    cat >/dev/null
    printf 'Status: install jq\n'
    exit 0
fi

width=${COLUMNS:-40}
case "$width" in '' | *[!0-9]* | 0*) width=40 ;; esac
# Claude Code reserves four columns even when statusLine.padding is zero.
width=$((width > 4 ? width - 4 : 1))
input=$(cat)
if ! directory=$(jq -r '.workspace.current_dir // .cwd // empty | strings' <<< "$input" 2>/dev/null); then
    exit 0
fi
branch=
if [ -n "$directory" ]; then
    branch=$(git -C "$directory" symbolic-ref --quiet --short HEAD 2>/dev/null)
fi
directory=${directory%/}
directory=${directory##*/}

jq -r --argjson width "$width" --arg directory "$directory" --arg branch "$branch" '
    def clean: gsub("[[:cntrl:]]"; "");

    def trim_to($columns):
        def prefix: if utf8bytelength < $columns then . else .[0:-1] | prefix end;
        if utf8bytelength <= $columns then . else .[0:$columns] | prefix + "~"
        end;

    # Increasing upper bounds and their ANSI 256-color palette.
    def color:
        if . < 10 then 245
        elif . < 30 then 34
        elif . < 50 then 118
        elif . < 70 then 226
        elif . < 90 then 208
        else 196 end;

    def percent($wide; $short):
        numbers | select(. >= 0 and . <= 100) |
        (if $width >= 54 then $wide else $short end) as $label |
        (if $width < 10 then floor else (. * 10 | floor) / 10 end | tostring) as $value |
        {text: ($label + " " + $value + "%"), color: color};

    # Keep usage values together when wrapping and measure before adding ANSI.
    def rows($separator):
        reduce .[] as $part ([];
            if length == 0 or (.[-1] | map(.text | utf8bytelength) | add)
                + (.[-1] | length) * ($separator | length)
                + ($part.text | utf8bytelength) > $width
            then . + [[$part]]
            else .[-1] += [$part]
            end
        ) | .[] | map(
            if has("color") then "\u001b[38;5;\(.color)m\(.text)\u001b[0m" else .text end
        ) | join($separator);

    def metadata:
        [(.model.display_name // .model.id // empty | strings), $directory, $branch]
        | map(clean | select(length > 0) | {text: trim_to($width)}) | rows(" | ");

    def usage:
        [
            (.context_window.used_percentage | percent("Context"; "Ctx")),
            (.rate_limits.five_hour.used_percentage | percent("5h used"; "5h")),
            (.rate_limits.seven_day.used_percentage | percent("7d used"; "7d"))
        ] | rows("  ");

    def session_stats:
        [
            (.context_window.total_input_tokens | numbers | {text: "In \(.)"}),
            (.context_window.total_output_tokens | numbers | {text: "Out \(.)"}),
            (.cost.total_cost_usd | numbers | {text: "$\((. * 1000 | round) / 1000)"})
        ] | map(.text |= trim_to($width)) | rows("  ");

    objects | metadata, usage, session_stats
' <<< "$input" 2>/dev/null
