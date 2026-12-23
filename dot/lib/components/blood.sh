# shellcheck shell=bash
# Blood: the Blood compiler toolchain on Linux. macOS gets it from packages/bundle
# (anomalyco/tap/blood). Upstream offers no Linux package, so Linux uses its official
# installer, which checks the release archive against its SHA-256 list.
define_component blood optional "Blood toolchain" linux

readonly BLOOD_INSTALL_URL="https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh"
# blood reads toolchains only from ~/.blood, so dot does not follow BLOOD_HOME.
readonly BLOOD_ROOT="$HOME/.blood"
readonly BLOOD_BIN="$BLOOD_ROOT/bin/blood"

# blood_run_installer: download the official installer to a file, then run it, so a
# partial download never runs. It does not edit shell files; conf.d/blood.fish sets PATH.
blood_run_installer() {
  local tmp failed=0

  tmp="$(mktemp -d "${TMPDIR:-/tmp}/dot-blood.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL "$BLOOD_INSTALL_URL" -o "$tmp/install.sh"; then
    print_error "Failed to download the Blood installer"
    failed=1
  elif ! sh "$tmp/install.sh" --root "$BLOOD_ROOT" </dev/null; then
    print_error "Failed to install Blood"
    failed=1
  fi
  rm -rf "$tmp"
  return "$failed"
}

component_blood_install() {
  if [[ -x "$BLOOD_BIN" ]]; then
    print_success "Blood is already installed"
    return 0
  fi

  print_info "Installing Blood into $(pretty_path "$BLOOD_ROOT")"
  blood_run_installer || return 1
  if [[ ! -x "$BLOOD_BIN" ]]; then
    print_error "Blood installation is incomplete; expected $(pretty_path "$BLOOD_BIN")"
    return 1
  fi
  print_success "Blood installed"
}

component_blood_update() {
  if [[ ! -x "$BLOOD_BIN" ]]; then
    component_blood_install
    return
  fi
  print_info "Updating Blood"
  "$BLOOD_BIN" update || {
    print_error "Failed to update Blood"
    return 1
  }
}

component_blood_check() {
  local command version

  if [[ ! -x "$BLOOD_BIN" ]]; then
    print_warning "Blood is missing; run 'dot init --only blood'"
    return 0
  fi
  version="$("$BLOOD_BIN" --version)" || {
    print_error "$(pretty_path "$BLOOD_BIN") does not run"
    return 1
  }
  print_success "$version"
  # blood calls clang, and lld for WebAssembly, when it builds a program.
  for command in clang ld.lld; do
    command_exists "$command" \
      || print_warning "Blood needs $command to build programs; run 'dot init --only packages'"
  done
}
