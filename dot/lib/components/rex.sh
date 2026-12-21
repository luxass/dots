# shellcheck shell=bash
# Rex: install it when it is missing, then configure it. Updates belong to
# Rex: the app's updater on macOS, apt or pacman on Linux.
#   install  offers Rex only when it is missing, then configures it
#   update   only configures: reloads init.lua and applies settings
# platforms/{macos,linux}/rex.sh hold each platform's steps. This file holds the
# component steps and the setup both platforms share: terminfo and agent skills.
define_component rex optional "Rex"

readonly REX_INSTALLATION_URL="https://www.superlogical.com/rex/docs/installation"

# shellcheck source=../../platforms/macos/rex.sh
source "$DOT_ROOT/platforms/macos/rex.sh"
# shellcheck source=../../platforms/linux/rex.sh
source "$DOT_ROOT/platforms/linux/rex.sh"

# rex_require_valid_config CLI: the Rex configuration (init.lua) loads.
rex_require_valid_config() {
  "$1" --autostart=false config check >/dev/null || {
    print_error "Rex configuration is invalid; run 'rex config check'"
    return 1
  }
}

# rex_reload_config CLI: reload init.lua in a running Rex server. Without a
# server there is nothing to reload.
rex_reload_config() {
  "$1" --autostart=false server status >/dev/null 2>&1 || return 0
  "$1" --autostart=false config reload >/dev/null || {
    print_error "Rex did not reload its configuration; run 'rex config reload'"
    return 1
  }
  print_success "Rex configuration reloaded"
}

rex_terminfo_ready() {
  "$1" --autostart=false terminfo status --json 2>/dev/null \
    | jq -e '.conclusion | type == "string" and startswith("Ready")' >/dev/null
}

# The Rex skill stub that `rex skill setup` writes into the shared skills folder.
readonly REX_SKILL_FILE="$SKILLS_DIR/rex/SKILL.md"
# Agents load the Rex skill only when asked, for example with /skill:rex,
# instead of on their own for every Rex-related prompt.
readonly REX_SKILL_MODEL_LINE="disable-model-invocation: true"

# rex_skill_hide_from_models: add REX_SKILL_MODEL_LINE to the Rex skill's front
# matter. `rex skill setup` writes the stub without it, so run this after every
# setup. A file without front matter is left alone.
rex_skill_hide_from_models() {
  local tmp

  [[ -f "$REX_SKILL_FILE" ]] || return 0
  grep -qxF "$REX_SKILL_MODEL_LINE" "$REX_SKILL_FILE" && return 0
  [[ "$(head -n 1 "$REX_SKILL_FILE")" == --- ]] || return 0

  tmp="$(mktemp "${TMPDIR:-/tmp}/dot-rex-skill.XXXXXX")" || return 1
  # Insert the line before the closing --- of the front matter.
  if ! awk -v line="$REX_SKILL_MODEL_LINE" '
    NR > 1 && !done && $0 == "---" { print line; done = 1 }
    { print }
  ' "$REX_SKILL_FILE" >"$tmp" || ! cat "$tmp" >"$REX_SKILL_FILE"; then
    rm -f "$tmp"
    print_error "Could not update $(pretty_path "$REX_SKILL_FILE")"
    return 1
  fi
  rm -f "$tmp"
  print_success "Rex skill now loads only when asked ($REX_SKILL_MODEL_LINE)"
}

# rex_skill_current_without_model_line CLI: Rex reports the stub as current
# once REX_SKILL_MODEL_LINE is removed. Rex calls any stub it did not write
# outdated, so ask it about a copy without the line, in a temporary HOME.
rex_skill_current_without_model_line() {
  local cli="$1" sandbox state

  [[ -f "$REX_SKILL_FILE" ]] || return 1
  sandbox="$(mktemp -d "${TMPDIR:-/tmp}/dot-rex-skill.XXXXXX")" || return 1
  if ! mkdir -p "$sandbox/.agents/skills/rex" \
    || ! grep -vxF "$REX_SKILL_MODEL_LINE" "$REX_SKILL_FILE" >"$sandbox/.agents/skills/rex/SKILL.md"; then
    rm -rf "$sandbox"
    return 1
  fi
  state="$(HOME="$sandbox" XDG_CONFIG_HOME="$sandbox/.config" "$cli" --autostart=false skill status --json 2>/dev/null \
    | jq -r 'first(.harnesses[] | select(.id == "pi") | .items[] | select(.kind == "skill") | .state) // empty' || true)"
  rm -rf "$sandbox"
  [[ "$state" == current ]]
}

# Print agent skill or hook items that are not current. Unsupported hooks
# (agents without hook support) are fine. A skill that is outdated only
# because of REX_SKILL_MODEL_LINE counts as current.
rex_agents_pending() {
  local cli="$1" pending

  pending="$("$cli" --autostart=false skill status --json \
    | jq -r '[.harnesses[] | select(.detected) | .id as $agent | .items[]
      | select(.state != "current" and .state != "unsupported")
      | "\($agent) \(.kind) \(.state)"] | .[]')" || return 1
  if [[ "$pending" == *" skill outdated"* ]] \
    && grep -qxF "$REX_SKILL_MODEL_LINE" "$REX_SKILL_FILE" 2>/dev/null \
    && rex_skill_current_without_model_line "$cli"; then
    pending="$(grep -v ' skill outdated$' <<<"$pending" || true)"
  fi
  if [[ -n "$pending" ]]; then
    printf '%s\n' "$pending"
  fi
}

# Install the xterm-rex terminfo entry. Rex writes it to ~/.terminfo, writes
# an ssh guard to ~/.config/rex/ssh_config (local, not in Git), and adds one
# Include line to ~/.ssh/config so hosts without the entry get xterm-256color.
rex_setup_terminfo() {
  local cli="$1"

  if rex_terminfo_ready "$cli"; then
    print_success "Rex terminfo is set up"
    return 0
  fi
  confirm "Install Rex terminfo (xterm-rex) and add an Include line to ~/.ssh/config?" y || {
    print_info "Skipping Rex terminfo; run 'rex terminfo setup' later"
    return 0
  }
  "$cli" --autostart=false terminfo setup >/dev/null || {
    print_error "rex terminfo setup failed; run it yourself to see why"
    return 1
  }
  if rex_terminfo_ready "$cli"; then
    print_success "Installed Rex terminfo (xterm-rex) and its ssh guard"
  else
    print_warning "Rex terminfo is installed but not ready; run 'rex terminfo status'"
  fi
}

# Install Rex's agent skill and session hooks. The skill lands in the shared
# skills folder and the Claude hook in the tracked ~/.claude/settings.json, so
# run it only when something is missing or outdated, then review the diff.
rex_setup_agents() {
  local cli="$1" pending

  rex_skill_hide_from_models || return 1
  pending="$(rex_agents_pending "$cli")" || {
    print_warning "Could not read Rex agent setup; run 'rex skill status'"
    return 0
  }
  if [[ -z "$pending" ]]; then
    print_success "Rex agent skill and hooks are set up"
    return 0
  fi
  print_info "Rex agent setup needed: $(comma_list <<<"$pending")"
  confirm "Install Rex's agent skill and hooks? Tracked files may change; review them before committing." y || {
    print_info "Skipping Rex agent setup; run 'rex skill setup' later"
    return 0
  }
  "$cli" --autostart=false skill setup >/dev/null || {
    print_error "rex skill setup failed; run it yourself to see why"
    return 1
  }
  rex_skill_hide_from_models || return 1
  print_success "Rex agent skill and hooks are set up"
}

# rex_check_optional_setup CLI: setup the user may decline: warn, never fail.
rex_check_optional_setup() {
  local cli="$1" pending

  if rex_terminfo_ready "$cli"; then
    print_success "Rex terminfo"
  else
    print_warning "Rex terminfo is not set up; run 'dot update --only rex' or 'rex terminfo setup'"
  fi
  if ! pending="$(rex_agents_pending "$cli")"; then
    print_warning "Could not read Rex agent setup; run 'rex skill status'"
  elif [[ -n "$pending" ]]; then
    print_warning "Rex agent setup is incomplete: $(comma_list <<<"$pending"); run 'dot update --only rex'"
  else
    print_success "Rex agent skill and hooks"
  fi
  if grep -qxF "$REX_SKILL_MODEL_LINE" "$REX_SKILL_FILE" 2>/dev/null; then
    print_success "Rex skill loads only when asked"
  else
    print_warning "Rex skill can load on its own; run 'dot update --only rex'"
  fi
}

component_rex_install() {
  if is_linux; then
    rex_install_linux && rex_configure_linux
  else
    rex_install_macos && rex_configure_macos
  fi
}

component_rex_update() {
  if is_linux; then
    rex_configure_linux
  else
    rex_configure_macos
  fi
}

component_rex_check() {
  if is_linux; then
    rex_check_linux
  else
    rex_check_macos
  fi
}
