# shellcheck shell=bash
# Standalone pnpm, pnpm-managed Node.js, pnpm globals, and package-manager policy.
define_component pnpm required "pnpm, Node.js, and pnpm globals"

# pnpm_export_path: PNPM_HOME/bin first on PATH (managed-path.sh).
pnpm_export_path() { export_managed_paths; }

in_pnpm_home() { [[ -n "$1" && "$1" == "$PNPM_HOME/bin/"* ]]; }

# The pnpm installer appends a "# pnpm" block to config.fish, which is a
# tracked file. Fish already gets PNPM_HOME from conf.d, so drop the block.
pnpm_remove_installer_block() {
  local config="$HOME/.config/fish/config.fish" tmp
  [[ -f "$config" ]] && grep -qx '# pnpm' "$config" || return 0
  # Replace the linked file, not Stow's symlink in HOME.
  config="$(realpath "$config")" || return 1

  tmp="$(mktemp "$config.XXXXXX")" || return 1
  awk '
    /^# pnpm$/ { skip = 1; next }
    skip && /^# pnpm end$/ { skip = 0; next }
    !skip { print }
  ' "$config" >"$tmp" && mv "$tmp" "$config"
}

pnpm_install_standalone() {
  local path version fish
  path="$(command -v pnpm 2>/dev/null || true)"
  if in_pnpm_home "$path"; then
    version="$(pnpm --version 2>/dev/null || true)"
    if [[ "${version%%.*}" =~ ^[0-9]+$ && "${version%%.*}" -ge "$PNPM_INSTALL_VERSION" ]]; then
      print_success "pnpm $version"
      return 0
    fi
  elif [[ -n "$path" ]]; then
    print_warning "pnpm at $path is not the standalone install in PNPM_HOME"
  fi

  fish="$(command -v fish 2>/dev/null)" || {
    print_error "Fish is required to install standalone pnpm"
    return 1
  }

  print_info "Installing standalone pnpm $PNPM_INSTALL_VERSION"
  # PNPM_NO_MODIFY_PATH: conf.d/pnpm.fish already sets PNPM_HOME, and pnpm setup
  # would rewrite the tracked config.fish (on Linux it replaced the Stow link).
  if ! curl -fsSL https://get.pnpm.io/install.sh | env PNPM_VERSION="$PNPM_INSTALL_VERSION" PNPM_NO_MODIFY_PATH=1 SHELL="$fish" sh -; then
    print_error "Failed to install pnpm"
    return 1
  fi
  pnpm_remove_installer_block || return 1
  hash -r

  if ! in_pnpm_home "$(command -v pnpm 2>/dev/null || true)"; then
    print_error "pnpm installed, but it does not resolve from PNPM_HOME"
    return 1
  fi
  print_success "pnpm installed"
}

pnpm_install_node() {
  print_info "Ensuring pnpm-managed Node.js $NODE_RUNTIME_VERSION"
  pnpm runtime set node "$NODE_RUNTIME_VERSION" -g -y || return 1
  hash -r

  if ! in_pnpm_home "$(command -v node 2>/dev/null || true)"; then
    print_error "pnpm set up Node.js, but node does not resolve from PNPM_HOME"
    return 1
  fi
  print_success "Node.js $(node --version)"
}

pnpm_install_globals() {
  local entry package command path

  for entry in "${PNPM_GLOBAL_PACKAGES[@]}"; do
    package="${entry%%:*}"
    command="${entry#*:}"
    path="$(command -v "$command" 2>/dev/null || true)"

    if in_pnpm_home "$path"; then
      if [[ "$command" != npm || "$(npm --version)" == "$NPM_RUNTIME_VERSION".* ]]; then
        print_success "$command"
        continue
      fi
      print_warning "npm is not the managed $NPM_RUNTIME_VERSION.x release"
    elif [[ -n "$path" ]]; then
      # Such as the pi that exe.dev's exeuntu image links in ~/.local/bin.
      print_info "$command at $(pretty_path "$path") was not installed by dot; it stays, and PNPM_HOME/bin comes first on PATH"
    fi

    print_info "Installing pnpm global $package"
    # sfw installs itself without the firewall; everything else goes through it.
    if [[ "$package" == sfw ]]; then
      pnpm add -g "$package" || return 1
    else
      sfw pnpm add -g "$package" || return 1
    fi
    hash -r

    if ! in_pnpm_home "$(command -v "$command" 2>/dev/null || true)"; then
      print_error "$package installed, but $command does not resolve from PNPM_HOME"
      return 1
    fi
    print_success "$command installed"
  done
}

pnpm_setup() {
  pnpm_install_standalone && pnpm_install_node && pnpm_install_globals
}

# pnpm_install_deps DIR LABEL: install a package.json's dependencies through sfw.
pnpm_install_deps() {
  local dir="$1" label="$2"
  [[ -f "$dir/package.json" ]] || return 0

  if ! command_exists sfw; then
    print_warning "Skipping $label dependencies until sfw is installed ('dot init')"
    return 0
  fi

  print_info "Installing $label dependencies"
  if ! (cd "$dir" && sfw pnpm install); then
    print_error "Failed to install $label dependencies in $(pretty_path "$dir")"
    return 1
  fi
}

pnpm_update() {
  local current latest

  if ! command_exists pnpm; then
    print_warning "pnpm is missing; skipping its update check"
    return 0
  fi

  current="$(pnpm --version)"
  if ! latest="$(pnpm view "pnpm@$PNPM_UPDATE_TAG" version 2>/dev/null)" || [[ -z "$latest" ]]; then
    print_warning "Could not check for a pnpm update"
    return 0
  fi
  if [[ "$current" == "$latest" ]]; then
    print_success "pnpm $current is current"
    return 0
  fi

  print_info "pnpm $latest is available (installed: $current)"
  confirm "Update pnpm to $latest?" n || return 0
  pnpm self-update "$latest" --yes || return 1
  hash -r
  print_success "pnpm $(pnpm --version)"
}

pnpm_update_node() {
  local current latest newest

  if ! command_exists pnpm || ! command_exists node || ! command_exists sfw; then
    print_warning "Skipping Node.js update; run 'dot init' to install pnpm, Node.js, and sfw"
    return 0
  fi

  current="$(pnpm list --global node --depth 0 --json \
    | node -p 'JSON.parse(require("fs").readFileSync(0, "utf8"))[0].dependencies.node.version')" || return 1
  if ! latest="$(curl -fsSL --connect-timeout 5 --max-time 20 https://nodejs.org/dist/index.tab \
    | awk -F '\t' -v target="$NODE_RUNTIME_VERSION" '
      NR > 1 && !version && (target == "latest" ||
        (target == "lts" && $10 != "-") ||
        $1 == "v" target || index($1, "v" target ".") == 1) {
        version = substr($1, 2)
      }
      END { if (version) print version; else exit 1 }
    ')" || [[ ! "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    print_warning "Could not check for a Node.js update"
    return 0
  fi

  newest="$(printf '%s\n' "$current" "$latest" | sort -V | tail -n 1)"
  if [[ "$newest" == "$current" ]]; then
    print_success "No Node.js update needed ($current)"
    return 0
  fi

  print_info "Node.js $latest is available (installed: $current)"
  confirm "Update Node.js to $latest?" n || return 0
  sfw pnpm runtime set node "$latest" -g -y || return 1
  hash -r
  print_success "Node.js $(node --version); restart Node.js applications to use the new runtime"
}

# pnpm_report_shadowed COMMAND: name other copies of COMMAND later on PATH.
# dot leaves them alone; PNPM_HOME/bin comes first, so they never run.
pnpm_report_shadowed() {
  local other

  while IFS= read -r other; do
    if [[ -z "$other" ]] || in_pnpm_home "$other"; then
      continue
    fi
    print_info "Another $1 at $(pretty_path "$other") is not managed by dot; the one in PNPM_HOME comes first on PATH"
  done < <(type -a -P "$1" 2>/dev/null | awk '!seen[$0]++')
}

pnpm_check_origins() {
  local command path failed=0

  for command in pnpm node npm npx sfw pi; do
    path="$(command -v "$command" 2>/dev/null || true)"
    if [[ -z "$path" ]]; then
      print_error "$command is missing; run 'dot init'"
      failed=1
    elif in_pnpm_home "$path"; then
      print_success "$command resolves from PNPM_HOME"
      pnpm_report_shadowed "$command"
    else
      print_error "$command is not managed by pnpm: $path"
      failed=1
    fi
  done

  return "$failed"
}

# effective_policy_check LABEL EXPECTED COMMAND...: the tool reports EXPECTED.
# Runs from HOME so project config cannot hide the global policy; environment
# overrides still count, because they change what installs actually use.
effective_policy_check() {
  local label="$1" expected="$2" actual
  shift 2
  actual="$(cd "$HOME" && "$@" 2>/dev/null)" || actual=''
  if [[ "$actual" == "$expected" ]]; then
    print_success "$label"
  else
    print_error "$label is '${actual:-unset}', expected '$expected'; check stow/runtime-policy and your environment"
    return 1
  fi
}

# policy_check FILE PATTERN LABEL: a tracked policy file contains a setting.
# Only for Bun, which has no command that prints its effective configuration.
policy_check() {
  if grep -Eq "$2" "$STOW_DIR/runtime-policy/$1" 2>/dev/null; then
    print_success "$3"
  else
    print_error "$3 is not set in stow/runtime-policy/$1"
    return 1
  fi
}

pnpm_check() {
  local failed=0
  pnpm_check_origins || failed=1
  effective_policy_check "npm ignore-scripts" true npm config get ignore-scripts || failed=1
  effective_policy_check "npm release age" 5 npm config get min-release-age || failed=1
  effective_policy_check "pnpm release age" 7200 pnpm config get minimumReleaseAge || failed=1
  effective_policy_check "pnpm strict release age" true pnpm config get minimumReleaseAgeStrict || failed=1
  effective_policy_check "pnpm build approval" false pnpm config get dangerouslyAllowAllBuilds || failed=1
  policy_check .bunfig.toml '^ignoreScripts = true$' "Bun ignoreScripts" || failed=1
  policy_check .bunfig.toml '^minimumReleaseAge = 432000$' "Bun release age" || failed=1
  return "$failed"
}

component_pnpm_install() { pnpm_setup; }

component_pnpm_update() {
  local failed=0
  pnpm_update || failed=1
  pnpm_update_node || failed=1
  return "$failed"
}

component_pnpm_check() { pnpm_check; }
