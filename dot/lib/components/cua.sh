# shellcheck shell=bash
define_component cua optional "Cua Driver"

readonly CUA_DRIVER_INSTALL_URL="https://cua.ai/driver/install.sh"
# shellcheck source=../../platforms/macos/cua.sh
source "$DOT_ROOT/platforms/macos/cua.sh"
# shellcheck source=../../platforms/linux/cua.sh
source "$DOT_ROOT/platforms/linux/cua.sh"

# The permission setup is a person step (component_cua_finish_on_desktop).
cua_print_linux_desktop_hint() {
  if is_linux; then
    print_info "Run cua-driver doctor in your graphical session to review desktop access."
  fi
}

component_cua_install() {
  local tmp failed=0

  if command_exists cua-driver; then
    print_success "Cua Driver is already installed"
    cua_print_linux_desktop_hint
    return 0
  fi

  tmp="$(mktemp -d "${TMPDIR:-/tmp}/dot-cua.XXXXXX")" || return 1
  print_info "Installing Cua Driver (stable)"
  if ! curl --proto '=https' --tlsv1.2 -fsSL "$CUA_DRIVER_INSTALL_URL" -o "$tmp/install.sh"; then
    print_error "Failed to download the Cua Driver installer"
    failed=1
  elif ! /bin/bash "$tmp/install.sh" --bin-dir "$HOME/.local/bin" --no-modify-path --channel stable --no-connect --no-test </dev/null; then
    print_error "Failed to install Cua Driver"
    failed=1
  fi
  rm -rf "$tmp"
  [[ "$failed" -eq 0 ]] || return 1
  hash -r

  if ! command_exists cua-driver || { is_macos && [[ ! -d "$CUA_DRIVER_APP" ]]; }; then
    if is_macos; then
      print_error "Cua Driver installation is incomplete; expected the CLI and $(pretty_path "$CUA_DRIVER_APP")"
    else
      print_error "Cua Driver installation is incomplete; expected cua-driver on PATH"
    fi
    return 1
  fi
  print_success "Cua Driver installed"
  cua_print_linux_desktop_hint
}

component_cua_update() {
  local state available daemon_running=false

  if ! command_exists cua-driver; then
    print_warning "Cua Driver is missing; run 'dot init'"
    return 0
  fi
  if ! command_exists jq; then
    print_error "Cua Driver update checks require jq"
    return 1
  fi
  state="$(cua-driver check-update --json)" || {
    print_error "Could not check for a Cua Driver update"
    return 1
  }
  available="$(jq -er '.update_available | if type == "boolean" then tostring else error("Invalid Cua update state") end' <<<"$state")" || {
    print_error "Invalid Cua Driver update response"
    return 1
  }
  if [[ "$available" == false ]]; then
    print_success "Cua Driver is current"
    return 0
  fi

  if cua-driver status >/dev/null 2>&1; then
    daemon_running=true
    print_warning "Updating Cua Driver stops its daemon and interrupts connected computer-use sessions"
    confirm "Stop the Cua Driver daemon and update? Reconnect Pi afterward." n || return 0
  else
    confirm "Update Cua Driver using its native installer?" n || return 0
  fi
  if [[ "$daemon_running" == true ]]; then
    cua-driver stop || {
      print_error "Could not stop the Cua Driver daemon; update canceled"
      return 1
    }
    if cua-driver status >/dev/null 2>&1; then
      print_error "Cua Driver daemon is still running or restarted; close computer-use sessions before retrying"
      return 1
    fi
  fi
  CUA_DRIVER_NO_CONNECT=1 CUA_DRIVER_NO_TEST=1 CUA_DRIVER_RS_NO_MODIFY_PATH=1 cua-driver update --apply || {
    print_error "Cua Driver update failed; inspect 'cua-driver --version' before retrying"
    return 1
  }
  hash -r
  cua-driver --version || return 1
  print_success "Cua Driver updated"
  print_info "Reconnect Pi's computer server after updating"
  # A new signing identity can need the macOS permissions again.
  print_info "Then check its permissions: dot doctor --only cua"
}

component_cua_check() {
  if ! command_exists cua-driver; then
    print_error "Cua Driver is missing; run 'dot init'"
    return 1
  fi
  cua-driver --version || return 1
  if is_macos; then
    cua_macos_check
  else
    cua_linux_check
  fi
}

component_cua_pending() {
  is_macos || return 0
  command_exists cua-driver || return 0
  cua_macos_pending_permissions
}

component_cua_finish_on_desktop() {
  print_info "Approve the macOS dialogs yourself"
  cua-driver permissions grant
}
