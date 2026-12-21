# shellcheck shell=bash
# Do not run interactive capture or permission probes from dot doctor.
cua_linux_check() {
  if [[ -n "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" || -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    print_warning "Cua Driver needs a local graphical session for desktop access"
  elif [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    print_info "Wayland capture and input depend on your compositor. Run cua-driver doctor locally."
  else
    print_info "Run cua-driver doctor locally to check X11 and accessibility support."
  fi
  if cua-driver status >/dev/null 2>&1; then
    print_success "Cua Driver daemon is running"
  else
    print_warning "Cua Driver daemon is stopped or unreachable"
  fi
}
