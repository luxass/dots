# shellcheck shell=bash
# DOT_CUA_DRIVER_APP: tests point this at a temporary directory.
readonly CUA_DRIVER_APP="${DOT_CUA_DRIVER_APP:-/Applications/CuaDriver.app}"

cua_macos_offer_permissions() {
  print_info "macOS permissions require your approval: cua-driver permissions grant"
  confirm "Open Cua Driver's macOS permission setup now? Approve the dialogs yourself." n || return 0
  cua-driver permissions grant || {
    print_error "Cua Driver permission setup did not complete; run 'cua-driver permissions grant' yourself"
    return 1
  }
}

cua_macos_check() {
  local permissions permission label failed=0
  if [[ ! -d "$CUA_DRIVER_APP" ]]; then
    print_error "Cua Driver signed app is missing: $(pretty_path "$CUA_DRIVER_APP")"
    failed=1
  elif ! codesign --verify --deep --strict "$CUA_DRIVER_APP" >/dev/null 2>&1; then
    print_error "Cua Driver app signature is invalid"
    failed=1
  else
    print_success "Cua Driver signed app"
  fi

  # Guard the permissions query: it can start a temporary daemon when stopped.
  if ! cua-driver status >/dev/null 2>&1; then
    print_warning "Cua Driver daemon is stopped or unreachable; connect Pi's computer server to start it"
    print_warning "macOS permissions are unknown while the daemon is unavailable"
    return "$failed"
  fi
  print_success "Cua Driver daemon is running"
  if ! command_exists jq; then
    print_error "Cua Driver permission checks require jq"
    return 1
  fi
  permissions="$(cua-driver permissions status --json)" || {
    print_error "Could not read Cua Driver permissions"
    return 1
  }
  for permission in accessibility screen_recording; do
    case "$permission" in
      accessibility) label="Accessibility" ;;
      screen_recording) label="Screen Recording" ;;
    esac
    if jq -e --arg permission "$permission" '.[$permission] == true' <<<"$permissions" >/dev/null; then
      print_success "Cua Driver $label permission"
    else
      print_error "Cua Driver $label permission is missing or unknown; run 'cua-driver permissions grant' yourself"
      failed=1
    fi
  done
  return "$failed"
}
