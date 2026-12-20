# shellcheck shell=bash
# rustup and a default toolchain. On Arch Linux, rustup comes from
# packages/pacman; elsewhere dot runs the official installer.
define_component rust optional "Rust (rustup)"

# rust_export_path: add cargo's bin directory to the end of PATH, so rustup is
# found and the managed order (PNPM_HOME/bin, then ~/.local/bin) stays first.
rust_export_path() {
  local bin="${CARGO_HOME:-$HOME/.cargo}/bin"
  case ":$PATH:" in
    *":$bin:"*) ;;
    *) export PATH="$PATH:$bin" ;;
  esac
}

# rust_default_toolchain: pacman's rustup starts without a toolchain, unlike
# the official installer, so set the stable one as the default when none is set.
rust_default_toolchain() {
  if rustup default >/dev/null 2>&1; then
    print_success "rustup"
    return 0
  fi
  print_info "Installing the stable Rust toolchain"
  rustup default stable || return 1
  print_success "rustup (stable toolchain)"
}

component_rust_install() {
  rust_export_path
  if command_exists rustup; then
    rust_default_toolchain
    return
  fi
  if [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    print_error "rustup is missing; it comes from packages/pacman: run 'dot init --only packages'"
    return 1
  fi

  print_info "Installing rustup"
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y || return 1
  hash -r
  command_exists rustup || {
    print_error "rustup installed, but it is not on PATH"
    return 1
  }
  print_success "rustup installed"
}

component_rust_check() {
  rust_export_path
  if ! command_exists rustup; then
    print_warning "rustup is missing; run 'dot init --only packages,rust'"
  elif ! rustup default >/dev/null 2>&1; then
    print_warning "rustup has no default toolchain; run 'dot init --only rust'"
  else
    print_success "rustup"
  fi
}
