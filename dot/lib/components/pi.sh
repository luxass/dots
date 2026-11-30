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

component_pi_install() { pi_install_dependencies; }

component_pi_update() {
  local failed=0
  pi_update_self || failed=1
  pi_install_dependencies || failed=1
  pi_update_extensions || failed=1
  return "$failed"
}

component_pi_check() { pi_check; }
