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

# Lock entries that skills_update_imports leaves alone. Cua Driver has local
# edits (LOCAL.md and a note in SKILL.md) that an update would delete.
readonly SKILLS_NOT_UPDATED='["cua-driver"]'

# skills_import_names LOCK: print the skills to update, one per line. Names
# become paths, so anything that is not a plain name is left out.
skills_import_names() {
  jq -r --argjson skip "$SKILLS_NOT_UPDATED" '
    .skills | keys[]
    | select(test("^[A-Za-z0-9][A-Za-z0-9._-]*$"))
    | select(. as $name | $skip | index($name) | not)
  ' "$1"
}

# skills_fetch_updates SCRATCH NAME...: run the skills CLI on the copy in
# SCRATCH. Only the CLI sees SCRATCH as HOME; pnpm keeps the real one, and with
# it the release-age policy.
skills_fetch_updates() {
  local scratch="$1"
  shift
  (
    cd "$scratch" || exit 1
    sfw pnpm --package=skills dlx \
      env -u XDG_STATE_HOME -u XDG_CONFIG_HOME HOME="$scratch" \
      skills update --global --yes "$@" </dev/null
  )
}

# skills_apply_updates SCRATCH DIR LOCK NAME...: copy the fetched skills and
# their lock into the repository.
skills_apply_updates() {
  local scratch="$1" dir="$2" lock="$3" name
  shift 3
  for name in "$@"; do
    rm -rf "${dir:?}/$name" || return 1
    cp -R "$scratch/.agents/skills/$name" "$dir/$name" || return 1
  done
  write_file_atomically "$lock" cat "$scratch/.agents/.skill-lock.json"
}

# skills_update_imports DIR LOCK: update the third-party skills in DIR that LOCK
# records. Agents read DIR directly, so the updates are fetched into a scratch
# copy first and applied only after a yes. An unreachable upstream is a
# warning: it must not stop dot update.
skills_update_imports() {
  local dir="$1" lock="$2" scratch name list dirty names=() paths=() changed=()

  if ! command_exists sfw || ! command_exists pnpm || ! command_exists jq; then
    print_warning "Skipping third-party skill updates until sfw, pnpm, and jq are installed ('dot init')"
    return 0
  fi
  list="$(skills_import_names "$lock")" || {
    print_warning "Cannot read the skills lock; skipping third-party skill updates"
    return 0
  }
  while IFS= read -r name; do
    [[ -n "$name" && -d "$dir/$name" ]] || continue
    names+=("$name")
    paths+=("$dir/$name")
  done <<<"$list"
  [[ "${#names[@]}" -gt 0 ]] || return 0

  # An update replaces whole directories. Git must be able to bring them back.
  if ! dirty="$(git -C "$dir" status --porcelain -- "$lock" "${paths[@]}")" || [[ -n "$dirty" ]]; then
    print_warning "Third-party skills have uncommitted changes; commit or stash them, then run 'dot update --only skills'"
    return 0
  fi

  scratch="$(mktemp -d "${TMPDIR:-/tmp}/dot-skills.XXXXXX")" || return 1
  print_info "Checking ${#names[@]} third-party skills for updates"
  if ! mkdir -p "$scratch/.agents/skills" \
    || ! cp "$lock" "$scratch/.agents/.skill-lock.json" \
    || ! cp -R "${paths[@]}" "$scratch/.agents/skills/" \
    || ! skills_fetch_updates "$scratch" "${names[@]}"; then
    rm -rf "$scratch"
    print_warning "Could not fetch skill updates; nothing changed"
    return 0
  fi

  for name in "${names[@]}"; do
    if [[ ! -f "$scratch/.agents/skills/$name/SKILL.md" ]]; then
      rm -rf "$scratch"
      print_warning "The update left skill $name without a SKILL.md; nothing changed"
      return 0
    fi
    diff -rq "$dir/$name" "$scratch/.agents/skills/$name" >/dev/null 2>&1 || changed+=("$name")
  done
  if [[ "${#changed[@]}" -eq 0 ]]; then
    rm -rf "$scratch"
    print_success "Third-party skills are current"
    return 0
  fi

  print_info "Skills with updates: $(printf '%s\n' "${changed[@]}" | comma_list)"
  print_info "Agents follow these files as soon as they are applied. Check any audit warnings above."
  if ! confirm "Apply these skill updates?" n; then
    rm -rf "$scratch"
    return 0
  fi
  if ! skills_apply_updates "$scratch" "$dir" "$lock" "${changed[@]}"; then
    rm -rf "$scratch"
    print_error "Could not copy every skill update; inspect 'git status' in $(pretty_path "$dir")"
    return 1
  fi
  rm -rf "$scratch"
  print_success "Skills updated; review and commit the changes in $(pretty_path "$dir")"
}

component_skills_update() {
  component_skills_install || return 1
  skills_update_imports "$SKILLS_DIR" "$SKILLS_LOCK"
}
