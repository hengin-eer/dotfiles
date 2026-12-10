# Agent skills: installed at user scope with the skills CLI
# (https://github.com/vercel-labs/skills) from the list in agent-skills.json.
#
# The CLI keeps the real files in ~/.agents/skills, which Codex and OpenCode
# read directly, and links them into the other agents' directories such as
# ~/.claude/skills. It records what it installed in ~/.agents/.skill-lock.json,
# but cannot restore user-scope skills from that file yet
# (vercel-labs/skills#683), so the list in this repository is the source of
# truth and every run installs each skill again.
#
# Skills follow their latest commit unless an entry sets "ref" to a tag or
# commit. A source that fails to install is reported and the rest continue.

SKILLS_MANIFEST=agent-skills.json
SKILLS_CLI=skills@latest

# Print one line per source: "<source>[@<ref>]<TAB><skill> <skill>...".
# Fail when the manifest does not have the expected shape.
skills_manifest_entries() {
    run_jq -r '
        def name: type == "string" and test("^[A-Za-z0-9][A-Za-z0-9._/:-]*$");
        if (.agents | type) != "array" or (.agents | length) == 0 or
            any(.agents[]; name | not) then
            error("agents must be a non-empty list of agent names")
        else . end |
        .sources[] |
        if (.source | name | not) then
            error("each source needs a GitHub owner/repo or URL in \"source\"")
        elif (.skills | type) != "array" or (.skills | length) == 0 or
            any(.skills[]; name | not) then
            error("\(.source): skills must be a non-empty list of skill names")
        elif has("ref") and (.ref | name | not) then
            error("\(.source): ref must be a tag or commit")
        else
            "\(.source)\(if has("ref") then "@" + .ref else "" end)\t\(.skills | join(" "))"
        end
    ' "$1"
}

skills_manifest_agents() {
    run_jq -r '.agents[]' "$1"
}

install_agent_skills() {
    local manifest="$DOTDIR/$SKILLS_MANIFEST"
    local entries
    local agents
    local agent
    local -a npx_command=("$DOTFILES_NIX_PROFILE/bin/mise" -C "$HOME" exec -- npx)
    local source
    local skill_list
    local skill
    local failed=
    local -a agent_args=()
    local -a skill_args=()

    [ -f "$manifest" ] || die "agent skills list not found: $manifest"
    if ! run_jq --version >/dev/null 2>&1; then
        if [ "$DRY_RUN" -eq 1 ]; then
            # jq is only planned, not installed, in dry-run mode.
            log "Install agent skills from $SKILLS_MANIFEST with npx $SKILLS_CLI (after jq)"
            return 0
        fi
        printf 'warning: jq is not available; skip agent skills (rerun the dotfiles installer)\n' >&2
        return 0
    fi
    entries=$(skills_manifest_entries "$manifest") ||
        die "invalid agent skills list: $manifest"
    agents=$(skills_manifest_agents "$manifest")
    while IFS= read -r agent; do
        agent_args+=(--agent "$agent")
    done <<EOF
$agents
EOF

    if [ "$DRY_RUN" -eq 0 ] && ! "${npx_command[@]}" --version >/dev/null 2>&1; then
        printf 'warning: mise could not run npx; skip agent skills\n' >&2
        return 0
    fi

    log "Install agent skills from $SKILLS_MANIFEST for: ${agents//$'\n'/ }"
    while IFS="$(printf '\t')" read -r source skill_list; do
        [ -n "$source" ] || continue
        skill_args=()
        for skill in $skill_list; do
            skill_args+=(--skill "$skill")
        done
        if [ "$DRY_RUN" -eq 1 ]; then
            print_command "${npx_command[@]}" --yes "$SKILLS_CLI" add "$source" \
                --global --yes "${agent_args[@]}" "${skill_args[@]}"
            continue
        fi
        log "Install agent skills: $source ($skill_list)"
        if ! run_tool_command "${npx_command[@]}" --yes "$SKILLS_CLI" add "$source" \
            --global --yes "${agent_args[@]}" "${skill_args[@]}" </dev/null; then
            printf 'warning: could not install agent skills from %s\n' "$source" >&2
            failed="$failed $source"
        fi
    done <<EOF
$entries
EOF

    if [ -n "$failed" ]; then
        printf 'warning: some agent skills were not installed:%s; rerun the installer to retry\n' \
            "$failed" >&2
    fi
}
