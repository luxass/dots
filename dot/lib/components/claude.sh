# shellcheck shell=bash
# Claude Code sign-in. packages/bundle installs it on macOS and arch_apps on
# Arch; the apt list has none.
define_component claude optional "Claude Code sign-in"

component_claude_install() { component_claude_check; }

component_claude_check() {
  if command_exists claude; then
    print_success "Claude Code is installed"
  else
    print_info "Claude Code is not installed; nothing to sign in to"
  fi
}

component_claude_pending() {
  local status

  command_exists claude || return 0
  status="$(run_with_time_limit 15 claude auth status --json 2>/dev/null)" && return 0
  # Any other failure is not a missing sign-in.
  jq -e '.loggedIn == false' <<<"$status" >/dev/null 2>&1 || return 1
  printf 'sign in to Claude Code\n'
}

component_claude_finish() {
  claude auth login
}
