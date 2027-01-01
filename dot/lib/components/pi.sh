# shellcheck shell=bash
# Pi: extension dependencies in the repository, Pi's own updates, and the
# shared settings, packages, and MCP servers. This file holds the component
# steps and the extension dependencies; pi-settings.sh and pi-mcp.sh hold the rest.
define_component pi optional "Pi extensions"

# Pi loads extensions from their real path in the repository, so their
# dependencies install there too. Git and Stow ignore node_modules.
readonly PI_PACKAGE_DIR="$STOW_DIR/pi/.pi"

# Exempt only the pinned Pi release from the workspace install's age check.
# Renovate updates this list in the same PR as package.json and pnpm-lock.yaml
# (the "pi" group in renovate.json).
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

# settings.json and mcp.json stay local to each machine and take shared values
# from the repository.
# shellcheck source=pi-settings.sh
source "$DOT_LIB_DIR/components/pi-settings.sh"
# shellcheck source=pi-mcp.sh
source "$DOT_LIB_DIR/components/pi-mcp.sh"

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

# pi_ensure_local_json FILE COPY_FILTER: make FILE a real file. A link into the
# repository (the old layout) becomes a copy, passed through the jq COPY_FILTER.
# A dead link or a missing file becomes {}. FILE must hold a JSON object.
pi_ensure_local_json() {
  local file="$1" filter="$2"

  if [[ -L "$file" && -e "$file" ]]; then
    local copy="$file.dot-local"
    if ! jq "$filter" "$file" >"$copy" || ! jq -e 'type == "object"' "$copy" >/dev/null; then
      rm -f "$copy"
      print_error "Could not copy linked $(pretty_path "$file")"
      return 1
    fi
    rm "$file" && mv "$copy" "$file" || return 1
    print_info "Now local to this machine: $(pretty_path "$file")"
    return 0
  fi
  if [[ -L "$file" ]]; then
    rm "$file" || return 1
  fi
  if [[ ! -e "$file" ]]; then
    mkdir -p "$(dirname "$file")" || return 1
    printf '{}\n' >"$file" || return 1
    print_info "Created $(pretty_path "$file")"
  fi
  if ! jq -e 'type == "object"' "$file" >/dev/null 2>&1; then
    print_error "Not a JSON object: $(pretty_path "$file")"
    return 1
  fi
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

pi_install_dependencies() {
  local stamp="$PI_PACKAGE_DIR/node_modules/.dot-install-fingerprint" fingerprint
  [[ -f "$PI_PACKAGE_DIR/package.json" ]] || return 0

  if ! command_exists sfw; then
    # The helper warns and returns success without installing anything.
    pnpm_install_deps "$PI_PACKAGE_DIR" "Pi extension"
    return $?
  fi

  if [[ -f "$stamp" ]] && fingerprint="$(pi_dependency_fingerprint)" \
    && [[ "$fingerprint" == "$(<"$stamp")" ]] && pi_dependencies_present; then
    print_success "Pi extension dependencies are current"
    return 0
  fi

  # A failed install can change node_modules. Do not keep its previous stamp.
  rm -f "$stamp" || return 1

  PNPM_CONFIG_MINIMUM_RELEASE_AGE_EXCLUDE="$PI_MINIMUM_RELEASE_AGE_EXCLUDE" \
    pnpm_install_deps "$PI_PACKAGE_DIR" "Pi extension" || return 1
  if ! pi_dependencies_present; then
    print_error "Pi extension dependencies are missing after install"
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
  [[ -f "$PI_PACKAGE_DIR/package.json" ]] || return 0
  if ! pi_dependencies_present; then
    print_error "Pi extension dependencies are missing; run 'dot init --only pi'"
    return 1
  fi
  print_success "Pi extension dependencies"
}

# Use Pi's checkout for both entry points. Stow may have left a directory
# of links to the old action, so let ensure_link back it up before replacing it.
pi_rex_transfer() {
  local mode="$1" agent checkout action legacy
  agent="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
  checkout="$agent/git/github.com/luxass/rex-transfer"
  action="$HOME/.config/rex/transfer_pi_session"
  legacy="$agent/extensions/rex-transfer.ts"

  [[ -f "$checkout/pi/index.ts" && -f "$checkout/rex/transfer_pi_session/run.lua" ]] || {
    print_error "Rex Transfer checkout missing; run 'dot init --only pi'"
    return 1
  }
  if [[ "$mode" == check ]]; then
    check_link "$action" "$checkout/rex/transfer_pi_session" "Rex Transfer action" "dot init --only pi" || return 1
    if [[ -e "$legacy" || -L "$legacy" ]]; then
      print_error "Duplicate Rex Transfer extension at $(pretty_path "$legacy")"
      return 1
    fi
    return 0
  fi
  ensure_link "$action" "$checkout/rex/transfer_pi_session" || return 1
  if [[ -L "$legacy" ]]; then
    backup_path "$legacy" || return 1
  elif [[ -e "$legacy" ]]; then
    print_error "Move the standalone extension at $(pretty_path "$legacy") before reloading Pi"
    return 1
  fi
}

pi_sync_configuration() {
  pi_sync_settings "$(pi_settings_file)" "$PI_SHARED_SETTINGS" "$(pi_packages_record)" || return 1
  command_exists pi || return 0
  pi_rex_transfer install
}

component_pi_install() {
  local failed=0
  pi_install_dependencies || failed=1
  pi_sync_configuration || failed=1
  pi_sync_mcp "$(pi_mcp_file)" "$PI_SHARED_MCP" "$(pi_mcp_record)" "$DOT_OS" || failed=1
  return "$failed"
}

component_pi_update() {
  local failed=0
  pi_update_self || failed=1
  pi_install_dependencies || failed=1
  pi_sync_configuration || failed=1
  pi_sync_mcp "$(pi_mcp_file)" "$PI_SHARED_MCP" "$(pi_mcp_record)" "$DOT_OS" || failed=1
  pi_update_extensions || failed=1
  return "$failed"
}

component_pi_check() {
  local failed=0
  pi_check || failed=1
  pi_check_settings "$(pi_settings_file)" "$PI_SHARED_SETTINGS" "$(pi_packages_record)" || failed=1
  pi_rex_transfer check || failed=1
  pi_check_mcp "$(pi_mcp_file)" "$PI_SHARED_MCP" "$(pi_mcp_record)" "$DOT_OS" || failed=1
  return "$failed"
}

# Sign in with ChatGPT, which Pi saves under its openai provider.
# --no-refresh keeps the probe from rewriting auth.json.
component_pi_pending() {
  local result

  command_exists pi || return 0
  result="$(run_with_time_limit 20 pi auth check --provider openai --no-refresh --json 2>/dev/null)" || true
  # An API key also makes the provider ready, but it is not a ChatGPT login.
  # Any other answer, such as an unknown provider, means dot cannot tell.
  case "$(jq -r '"\(.status) \(.authType // .reason)"' <<<"$result" 2>/dev/null)" in
    'ready oauth') ;;
    'ready api_key' | 'not_ready credentials_not_configured') printf 'sign in to ChatGPT in Pi\n' ;;
    *) return 1 ;;
  esac
}

component_pi_finish() {
  if has_desktop_session; then
    pi auth login openai
  else
    # Pi prints the sign-in link; paste the final redirect URL back into it.
    pi auth login openai --no-browser
  fi
}
