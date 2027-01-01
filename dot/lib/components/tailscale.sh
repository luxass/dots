# shellcheck shell=bash
# Tailscale sign-in on macOS. packages/bundle installs the app.
define_component tailscale optional "Tailscale sign-in" darwin

# DOT_TAILSCALE_APP: tests point this at a temporary directory.
readonly TAILSCALE_APP="${DOT_TAILSCALE_APP:-/Applications/Tailscale.app}"
readonly TAILSCALE_MACHINES_URL="https://login.tailscale.com/admin/machines"

# tailscale_backend_state: print Running, NeedsLogin, NeedsMachineAuth, Stopped,
# and so on. Prints nothing when the app is not running. The app's own binary
# works before the optional command-line tool is installed.
tailscale_backend_state() {
  local state
  state="$(TAILSCALE_BE_CLI=1 run_with_time_limit 10 "$TAILSCALE_APP/Contents/MacOS/Tailscale" status --json 2>/dev/null)" || true
  jq -r '.BackendState // empty' <<<"$state" 2>/dev/null || true
}

component_tailscale_install() { component_tailscale_check; }

component_tailscale_check() {
  if [[ -d "$TAILSCALE_APP" ]]; then
    print_success "Tailscale is installed"
  else
    print_warning "Tailscale is missing; run 'dot init --only packages'"
  fi
}

component_tailscale_pending() {
  [[ -d "$TAILSCALE_APP" ]] || return 0
  command_exists jq || {
    printf 'jq is missing\n'
    return 1
  }
  case "$(tailscale_backend_state)" in
    # Stopped means signed in and switched off, which can be on purpose.
    Running | Starting | Stopped) ;;
    NeedsMachineAuth) printf 'approve this Mac in the Tailscale admin console\n' ;;
    NeedsLogin) printf 'sign in to Tailscale\n' ;;
    *) printf 'open Tailscale, and sign in if it asks\n' ;;
  esac
}

component_tailscale_finish_on_desktop() {
  if [[ "$(tailscale_backend_state)" == NeedsMachineAuth ]]; then
    open "$TAILSCALE_MACHINES_URL"
  else
    open -a "$TAILSCALE_APP"
  fi
}
