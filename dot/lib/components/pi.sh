# shellcheck shell=bash
# Pi: public extension dependencies in ~/.pi and updates.
define_component pi optional "Pi extensions"

# Pi loads extensions from their real path in the repository, so their
# dependencies install there too. Git and Stow ignore node_modules.
readonly PI_PACKAGE_DIR="$STOW_DIR/pi/.pi"

# Exempt only the pinned Pi release from the workspace install's age check.
# Review this list when bumping Pi in package.json and pnpm-lock.yaml.
readonly PI_MINIMUM_RELEASE_AGE_EXCLUDE='[
  "@earendil-works/pi-agent-core@1.7.0",
  "@earendil-works/pi-ai@1.7.0",
  "@earendil-works/pi-codemode@1.7.0",
  "@earendil-works/pi-coding-agent@1.7.0",
  "@earendil-works/pi-mcp@1.7.0",
  "@earendil-works/pi-schema@1.7.0",
  "@earendil-works/pi-telemetry@1.7.0",
  "@earendil-works/pi-tui@1.7.0"
]'

# Shared Pi settings and packages. Each machine keeps a real settings.json, so
# deviceId, defaultProvider, defaultModel, and Pi's own writes stay local.
# Dot copies the keys under "settings" into it and installs "packages".
readonly PI_SHARED_SETTINGS="$PI_PACKAGE_DIR/agent/settings.shared.json"

# jq: the source of a package entry. Entries are strings or objects with filters.
readonly PI_JQ_SOURCE='def source: if type == "string" then . else .source end;'

pi_settings_file() { printf '%s/settings.json\n' "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"; }

# The packages dot installed from the shared list, so it removes only those.
pi_packages_record() { printf '%s/pi-packages.json\n' "$STATE_DIR"; }

# pi_shared_settings_valid SHARED: settings is an object, packages a list of strings.
pi_shared_settings_valid() {
  jq -e '(.settings | type == "object") and (.packages | type == "array")
    and all(.packages[]; type == "string")' "$1" >/dev/null 2>&1
}

# pi_write_json_atomically TARGET JQ_ARGS...: run jq into a temporary file beside
# TARGET, check that the result is a JSON object, then rename it over TARGET.
# On any failure TARGET is unchanged.
pi_write_json_atomically() {
  local target="$1" tmp
  shift
  tmp="$(mktemp "$target.XXXXXX")" || return 1
  if ! jq "$@" >"$tmp" || ! jq -e 'type == "object"' "$tmp" >/dev/null; then
    rm -f "$tmp"
    return 1
  fi
  mv "$tmp" "$target" || {
    rm -f "$tmp"
    return 1
  }
}

# pi_ensure_local_settings SETTINGS: make SETTINGS a real file. A link into the
# repository (the old layout) becomes a copy without deviceId, because every
# machine shared the linked one; Pi creates a new one on first use. A dead link
# or a missing file becomes {}.
pi_ensure_local_settings() {
  local settings="$1"

  if [[ -L "$settings" && -e "$settings" ]]; then
    local copy="$settings.dot-local"
    if ! jq 'del(.deviceId)' "$settings" >"$copy" \
      || ! jq -e 'type == "object"' "$copy" >/dev/null; then
      rm -f "$copy"
      print_error "Could not copy linked Pi settings $(pretty_path "$settings")"
      return 1
    fi
    rm "$settings" && mv "$copy" "$settings" || return 1
    print_info "Pi settings are now local to this machine: $(pretty_path "$settings")"
    return 0
  fi
  if [[ -L "$settings" ]]; then
    rm "$settings" || return 1
  fi
  if [[ ! -e "$settings" ]]; then
    mkdir -p "$(dirname "$settings")" || return 1
    printf '{}\n' >"$settings" || return 1
    print_info "Created local Pi settings: $(pretty_path "$settings")"
  fi
  if ! jq -e 'type == "object"' "$settings" >/dev/null 2>&1; then
    print_error "Pi settings are not a JSON object: $(pretty_path "$settings")"
    return 1
  fi
}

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
  local record='{"packages":[]}'
  [[ -f "$3" ]] && record="$(cat "$3")"
  jq -r --slurpfile shared "$2" --argjson record "$record" "$PI_JQ_SOURCE"'
    [.packages[]? | source] - $shared[0].packages - $record.packages | .[]' "$1"
}

# pi_sync_packages SETTINGS SHARED RECORD: install missing shared packages
# through Socket Firewall (newest release: the same scoped age exception as
# pi_update_extensions), then remove the ones the shared list dropped. Pi's own
# commands edit SETTINGS. The record changes only after every step succeeds.
pi_sync_packages() {
  local settings="$1" shared="$2" record="$3" source to_add to_remove

  to_add="$(pi_packages_to_add "$settings" "$shared")" || return 1
  to_remove="$(pi_packages_to_remove "$settings" "$shared" "$record")" || return 1
  while IFS= read -r source; do
    [[ -n "$source" ]] || continue
    print_info "Installing Pi package $source"
    NPM_CONFIG_MIN_RELEASE_AGE=0 PNPM_CONFIG_MINIMUM_RELEASE_AGE=0 sfw pi install "$source" </dev/null || {
      print_error "Failed to install Pi package $source; nothing was removed"
      return 1
    }
  done <<<"$to_add"
  while IFS= read -r source; do
    [[ -n "$source" ]] || continue
    print_info "Removing Pi package $source (dropped from the shared list)"
    pi remove "$source" </dev/null || {
      print_error "Failed to remove Pi package $source"
      return 1
    }
  done <<<"$to_remove"
  mkdir -p "$(dirname "$record")" || return 1
  pi_write_json_atomically "$record" '{packages}' "$shared" || return 1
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
  return 0
}

# Hash the inputs and their paths, so adding, removing, or moving a manifest
# changes the fingerprint. The extension glob matches pnpm-workspace.yaml.
pi_dependency_fingerprint() (
  local node_version pnpm_version inputs digest policy=""
  export LC_ALL=C
  shopt -s nullglob
  cd "$PI_PACKAGE_DIR" || return 1

  node_version="$(node --version)" && [[ -n "$node_version" ]] || return 1
  pnpm_version="$(pnpm --version)" && [[ -n "$pnpm_version" ]] || return 1
  inputs="$(sha256_digest pnpm-lock.yaml pnpm-workspace.yaml package.json agent/extensions/*/package.json)" || return 1
  if [[ -f "$STOW_DIR/runtime-policy/.config/pnpm/config.yaml" ]]; then
    policy="$(cd "$STOW_DIR" && sha256_digest runtime-policy/.config/pnpm/config.yaml)" || return 1
  fi
  digest="$(printf '%s\n' "$node_version" "$pnpm_version" "$inputs" "$policy" "$PI_MINIMUM_RELEASE_AGE_EXCLUDE" | sha256_digest)" || return 1
  printf '%s\n' "${digest%% *}"
)

# Check the required direct dependencies at each workspace package, not just
# the root node_modules directory. The lockfile is not proof of installed links.
pi_dependencies_present() (
  local paths path
  shopt -s nullglob
  cd "$PI_PACKAGE_DIR" || return 1
  paths="$(jq -r '
    input_filename as $manifest
    | ((.dependencies // {} | keys) + (.devDependencies // {} | keys)
      - (.optionalDependencies // {} | keys) | unique[])
    | ($manifest | rtrimstr("package.json")) + "node_modules/" + . + "/package.json"
  ' package.json agent/extensions/*/package.json)" || return 1
  while IFS= read -r path; do
    [[ -z "$path" || -f "$path" ]] || return 1
  done <<<"$paths"
)

# A plain pnpm install can leave mpl without dist/ (see pi_install_dependencies).
pi_mpl_built() {
  [[ -f "$PI_PACKAGE_DIR/agent/extensions/mpl/node_modules/mpl/dist/browser/index.js" ]]
}

pi_install_dependencies() {
  local stamp="$PI_PACKAGE_DIR/node_modules/.dot-install-fingerprint" fingerprint
  [[ -f "$PI_PACKAGE_DIR/package.json" ]] || return 0

  if ! command_exists sfw; then
    # The helper warns and returns success without installing anything.
    pnpm_install_deps "$PI_PACKAGE_DIR" "Pi extension"
    return $?
  fi

  if [[ -f "$stamp" ]] && fingerprint="$(pi_dependency_fingerprint)" \
    && [[ "$fingerprint" == "$(<"$stamp")" ]] && pi_dependencies_present && pi_mpl_built; then
    print_success "Pi extension dependencies are current"
    return 0
  fi

  # A failed install can change node_modules. Do not keep its previous stamp.
  rm -f "$stamp" || return 1

  # pnpm uses npm to run mpl's prepare script. Override npm's ignore-scripts
  # for this install only. The workspace's allowBuilds list still applies.
  NPM_CONFIG_IGNORE_SCRIPTS=false \
    PNPM_CONFIG_MINIMUM_RELEASE_AGE_EXCLUDE="$PI_MINIMUM_RELEASE_AGE_EXCLUDE" \
    pnpm_install_deps "$PI_PACKAGE_DIR" "Pi extension" || return 1
  if ! pi_dependencies_present || ! pi_mpl_built; then
    print_error "Pi extension dependencies are missing or mpl is not built after install"
    return 1
  fi

  # pnpm can update the lockfile during install. Record the final inputs.
  if ! fingerprint="$(pi_dependency_fingerprint)" || ! printf '%s\n' "$fingerprint" >"$stamp"; then
    print_warning "Could not record the Pi extension dependency fingerprint"
  fi
}

# Pi's camelCase pnpm flag doesn't override pnpm 12's release-age policy, so
# both updates set the supported env override for that one command.
pi_update_self() {
  if ! command_exists pi; then
    print_warning "Pi is missing; skipping its update"
    return 0
  fi
  PNPM_CONFIG_MINIMUM_RELEASE_AGE=0 sfw pi update --self || {
    print_error "Failed to update Pi"
    return 1
  }
}

pi_update_extensions() {
  command_exists pi || return 0
  confirm "Update installed Pi extension packages?" n || return 0
  NPM_CONFIG_MIN_RELEASE_AGE=0 PNPM_CONFIG_MINIMUM_RELEASE_AGE=0 sfw pi update --extensions || {
    print_error "Failed to update Pi extensions"
    return 1
  }
  print_success "Pi extensions updated"
}

pi_check() {
  local failed=0

  if [[ -f "$PI_PACKAGE_DIR/package.json" ]]; then
    if pi_dependencies_present; then
      print_success "Pi extension dependencies"
    else
      print_error "Pi extension dependencies are missing; run 'dot init --only pi'"
      failed=1
    fi
    if pi_mpl_built; then
      print_success "mpl chart library is built"
    else
      print_error "mpl build output is missing; run 'dot init --only pi', not a plain pnpm install"
      failed=1
    fi
  fi
  return "$failed"
}

component_pi_install() {
  local failed=0
  pi_install_dependencies || failed=1
  pi_sync_settings "$(pi_settings_file)" "$PI_SHARED_SETTINGS" "$(pi_packages_record)" || failed=1
  return "$failed"
}

component_pi_update() {
  local failed=0
  pi_update_self || failed=1
  pi_install_dependencies || failed=1
  pi_sync_settings "$(pi_settings_file)" "$PI_SHARED_SETTINGS" "$(pi_packages_record)" || failed=1
  pi_update_extensions || failed=1
  return "$failed"
}

component_pi_check() {
  local failed=0
  pi_check || failed=1
  pi_check_settings "$(pi_settings_file)" "$PI_SHARED_SETTINGS" "$(pi_packages_record)" || failed=1
  return "$failed"
}
