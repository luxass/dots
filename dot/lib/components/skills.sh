# shellcheck shell=bash
# Native skills CLI: share global skill files and its global lock with the repo.
# These links belong to this component, not to GNU Stow's file inventory.
define_component skills required "Shared agent skills"

# skills_link_value TARGET: print the value of a link in ~/.agents to TARGET, a
# path in the repository. Relative when the repository lives under HOME, so
# the link survives a HOME that moves. Otherwise absolute: counting ".." hops
# up from HOME breaks when a directory above HOME is itself a link, as /var is
# on macOS.
skills_link_value() {
  if [[ "$DOTFILES_DIR" == "$HOME"/* ]]; then
    printf '../%s\n' "${1#"$HOME"/}"
  else
    printf '%s\n' "$1"
  fi
}

# skills_managed_links: print "LINK<TAB>SOURCE<TAB>LABEL" for each link this
# component owns. ~/.claude/skills points through ~/.agents/skills, so it comes
# first: removing links in this order never leaves one dangling.
skills_managed_links() {
  printf '%s\t%s\t%s\n' \
    "$HOME/.claude/skills" "$SKILLS_DIR" "Claude skills link" \
    "$HOME/.agents/skills" "$SKILLS_DIR" "Agent skills link" \
    "$HOME/.agents/.skill-lock.json" "$SKILLS_LOCK" "Skills fallback lock link" \
    "$SKILLS_STATE_LOCK" "$SKILLS_LOCK" "Skills XDG lock link"
}

component_skills_install() {
  local agents="$HOME/.agents"

  # Keep HOME local while the native skills CLI writes to shared/agents/.
  if [[ -L "$agents" || (-e "$agents" && ! -d "$agents") ]]; then
    backup_path "$agents" || return 1
  fi
  mkdir -p "$agents" "$SKILLS_DIR" || return 1
  ensure_link "$agents/skills" "$(skills_link_value "$SKILLS_DIR")" || return 1
  ensure_link "$agents/.skill-lock.json" "$(skills_link_value "$SKILLS_LOCK")" || return 1
  ensure_link "$SKILLS_STATE_LOCK" "$SKILLS_LOCK" || return 1
  ensure_link "$HOME/.claude/skills" "$agents/skills"
}

# skills_remove_links: remove the links that component_skills_install created,
# and only while they still point into the repository. `dot unstow` runs it.
skills_remove_links() {
  local link source label

  while IFS=$'\t' read -r link source label; do
    if [[ -L "$link" ]] && same_path "$link" "$source"; then
      rm "$link" || return 1
    fi
  done < <(skills_managed_links)
}

component_skills_check() {
  local link source label failed=0

  while IFS=$'\t' read -r link source label; do
    check_link "$link" "$source" "$label" "dot init --only skills" || failed=1
  done < <(skills_managed_links)

  command_exists jq || {
    print_error "jq is missing; install it with 'dot init --only packages'"
    return 1
  }
  if jq -e '.version == 3 and (.skills | type == "object")' "$SKILLS_LOCK" >/dev/null; then
    print_success "Native global skills lock"
    if jq -e '.skills | length == 0' "$SKILLS_LOCK" >/dev/null; then
      print_info "No upstreams recorded yet; re-add external imports with 'sfw pnpx skills add SOURCE -g'"
    fi
  else
    print_error "Invalid global skills lock at $(pretty_path "$SKILLS_LOCK")"
    failed=1
  fi
  return "$failed"
}
