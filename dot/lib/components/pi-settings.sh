# shellcheck shell=bash
# Part of the pi component (pi.sh sources this file): shared Pi settings and packages.
# Each machine keeps a real settings.json for deviceId and other local keys.
# Dot syncs the startup provider, model, and other keys under
# "settings" in the shared file into it and installs "packages".

readonly PI_SHARED_SETTINGS="$PI_PACKAGE_DIR/agent/settings.shared.json"

# jq: the source of a package entry. Entries are strings or objects with filters.
readonly PI_JQ_SOURCE='def source: if type == "string" then . else .source end;'

pi_settings_file() { printf '%s/settings.json\n' "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"; }

# The record of the packages dot installed from the shared list. Dot removes
# only those. A package that was already installed when the shared list named
# it belongs to the user and is never recorded.
pi_packages_record() { printf '%s/pi-packages.json\n' "$STATE_DIR"; }

# pi_packages_owned RECORD: the packages dot installed, as a JSON list.
pi_packages_owned() {
  if [[ -f "$1" ]]; then
    jq -c '.packages // []' "$1"
  else
    printf '[]\n'
  fi
}

# pi_record_owned_packages RECORD JSON_LIST: save the packages dot installed.
pi_record_owned_packages() {
  mkdir -p "$(dirname "$1")" || return 1
  # shellcheck disable=SC2016 # $packages is a jq variable, not a shell one
  pi_write_json_atomically "$1" -n --argjson packages "$2" '{packages: $packages}'
}

# pi_shared_settings_valid SHARED: settings is an object, packages a list of strings.
pi_shared_settings_valid() {
  jq -e '(.settings | type == "object") and (.packages | type == "array")
    and all(.packages[]; type == "string")' "$1" >/dev/null 2>&1
}

# pi_ensure_local_settings SETTINGS: every machine shared the linked deviceId, so
# the copy drops it. Pi creates a new one on first use.
pi_ensure_local_settings() { pi_ensure_local_json "$1" 'del(.deviceId)'; }

# pi_settings_match SETTINGS SHARED: every shared setting already has its value.
pi_settings_match() {
  jq -e --slurpfile shared "$2" '(. * $shared[0].settings) == .' "$1" >/dev/null 2>&1
}

# pi_apply_shared_settings SETTINGS SHARED: copy the shared settings into
# SETTINGS (shared values win, objects merge, other keys stay). Backs up first.
pi_apply_shared_settings() {
  local settings="$1" shared="$2" backup

  if pi_settings_match "$settings" "$shared"; then
    return 0
  fi
  backup="$BACKUP_ROOT/$DOT_RUN_ID/${settings#"$HOME"/}"
  if ! mkdir -p "$(dirname "$backup")" || ! cp -p "$settings" "$backup"; then
    print_error "Could not back up $(pretty_path "$settings")"
    return 1
  fi
  # shellcheck disable=SC2016 # $shared is a jq variable, not a shell one
  pi_write_json_atomically "$settings" --slurpfile shared "$shared" '. * $shared[0].settings' "$settings" || {
    print_error "Could not apply shared Pi settings; $(pretty_path "$settings") is unchanged"
    return 1
  }
  print_success "Applied shared Pi settings (backup: $(pretty_path "$backup"))"
}

# pi_packages_to_add SETTINGS SHARED: shared packages SETTINGS does not list.
pi_packages_to_add() {
  jq -r --slurpfile shared "$2" "$PI_JQ_SOURCE"'
    [.packages[]? | source] as $have | $shared[0].packages - $have | .[]' "$1"
}

# pi_packages_to_remove SETTINGS SHARED RECORD: packages dot installed before
# that the shared list dropped and SETTINGS still lists. No record, no removals.
pi_packages_to_remove() {
  [[ -f "$3" ]] || return 0
  jq -r --slurpfile shared "$2" --slurpfile record "$3" "$PI_JQ_SOURCE"'
    [.packages[]? | source] as $have
    | ($record[0].packages - $shared[0].packages) as $dropped
    | $have - ($have - $dropped) | .[]' "$1"
}

# pi_packages_local_extras SETTINGS SHARED RECORD: packages dot does not manage.
pi_packages_local_extras() {
  local owned
  owned="$(pi_packages_owned "$3")" || return 1
  jq -r --slurpfile shared "$2" --argjson owned "$owned" "$PI_JQ_SOURCE"'
    [.packages[]? | source] - $shared[0].packages - $owned | .[]' "$1"
}

# pi_sync_packages SETTINGS SHARED RECORD: install missing shared packages
# through Socket Firewall (newest release: the same scoped age exception as
# pi_update_extensions), then remove the ones dot installed that the shared
# list dropped. Pi's own commands edit SETTINGS. Each install is recorded at
# once, so a later failure does not lose it. Nothing is removed after a failed
# install.
pi_sync_packages() {
  local settings="$1" shared="$2" record="$3" source to_add to_remove owned

  to_add="$(pi_packages_to_add "$settings" "$shared")" || return 1
  to_remove="$(pi_packages_to_remove "$settings" "$shared" "$record")" || return 1
  owned="$(pi_packages_owned "$record")" || return 1
  while IFS= read -r source; do
    [[ -n "$source" ]] || continue
    print_info "Installing Pi package $source"
    NPM_CONFIG_MIN_RELEASE_AGE=0 PNPM_CONFIG_MINIMUM_RELEASE_AGE=0 sfw pi install "$source" </dev/null || {
      print_error "Failed to install Pi package $source; nothing was removed"
      return 1
    }
    owned="$(jq -c --arg source "$source" '. + [$source] | unique' <<<"$owned")" || return 1
    pi_record_owned_packages "$record" "$owned" || return 1
  done <<<"$to_add"
  while IFS= read -r source; do
    [[ -n "$source" ]] || continue
    print_info "Removing Pi package $source (dropped from the shared list)"
    pi remove "$source" </dev/null || {
      print_error "Failed to remove Pi package $source"
      return 1
    }
  done <<<"$to_remove"
  # Forget the packages the shared list no longer has.
  # shellcheck disable=SC2016 # $shared is a jq variable, not a shell one
  owned="$(jq -c --slurpfile shared "$shared" '. - (. - $shared[0].packages)' <<<"$owned")" || return 1
  pi_record_owned_packages "$record" "$owned"
}

# pi_sync_settings SETTINGS SHARED RECORD: the whole sync, in a safe order.
pi_sync_settings() {
  local settings="$1" shared="$2" record="$3"

  if ! pi_shared_settings_valid "$shared"; then
    print_error "Shared Pi settings are invalid: $(pretty_path "$shared")"
    return 1
  fi
  # Pi names its process "pi".
  if pgrep -x pi >/dev/null 2>&1; then
    print_warning "Pi is running; it can save an older settings.json when it exits. Check with 'dot doctor --only pi'"
  fi
  pi_ensure_local_settings "$settings" || return 1
  pi_apply_shared_settings "$settings" "$shared" || return 1
  if ! command_exists pi; then
    print_warning "Pi is missing; skipping Pi packages"
    return 0
  fi
  pi_sync_packages "$settings" "$shared" "$record" || return 1
  print_success "Pi settings and packages match the shared file"
}

# pi_check_settings SETTINGS SHARED RECORD: report drift without changing anything.
pi_check_settings() {
  local settings="$1" shared="$2" record="$3" list

  if ! pi_shared_settings_valid "$shared"; then
    print_error "Shared Pi settings are invalid: $(pretty_path "$shared")"
    return 1
  fi
  if [[ -L "$settings" || ! -f "$settings" ]]; then
    print_warning "Pi settings are not a local file yet; run 'dot init --only pi'"
    return 0
  fi
  if pi_settings_match "$settings" "$shared"; then
    print_success "Pi settings match the shared file"
  else
    print_warning "Pi settings differ from the shared file; run 'dot update --only pi'"
  fi
  list="$(pi_packages_to_add "$settings" "$shared" | paste -sd ' ' -)"
  [[ -z "$list" ]] || print_warning "dot update will install Pi packages: $list"
  list="$(pi_packages_to_remove "$settings" "$shared" "$record" | paste -sd ' ' -)"
  [[ -z "$list" ]] || print_warning "dot update will remove Pi packages: $list"
  list="$(pi_packages_local_extras "$settings" "$shared" "$record" | paste -sd ' ' -)"
  [[ -z "$list" ]] || print_info "Local extra Pi packages (kept): $list"

  # A manually installed fork survives the migration to the upstream package.
  if jq -e "$PI_JQ_SOURCE"'
    [.packages[]? | source | strings
      | capture("^(?:git:)?(?:https?://|ssh://git@|git@)?github[.]com[:/](?<owner>luxass|dmmulroy)/rex-sdk(?:[.]git)?(?:[@#].*)?$"; "i")
      | .owner | ascii_downcase] | unique | length == 2
  ' "$settings" >/dev/null; then
    print_error "Duplicate Rex SDK packages: luxass/rex-sdk and dmmulroy/rex-sdk. Remove the fork from Pi and reload to avoid registering Rex tools twice."
    return 1
  fi
  return 0
}
