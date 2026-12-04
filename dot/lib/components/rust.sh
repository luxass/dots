# shellcheck shell=bash
# rustup, installed with the official installer.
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

component_rust_install() {
  rust_export_path
  if command_exists rustup; then
    print_success "rustup"
    return 0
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
  if command_exists rustup; then
    print_success "rustup"
  else
    print_warning "rustup is missing; run 'dot init --only rust'"
  fi
}
