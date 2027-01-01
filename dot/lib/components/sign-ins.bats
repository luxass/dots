#!/usr/bin/env bats
# The sign-in components: tailscale, claude, and Pi's ChatGPT login, with stub commands.
# shellcheck disable=SC2329 # the components call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  unset SSH_CONNECTION SSH_CLIENT SSH_TTY
  COMMAND_LOG="$DOT_TEST_TMP/commands"
  : >"$COMMAND_LOG"
  open() { printf 'open %s\n' "$*" >>"$COMMAND_LOG"; }
}

teardown() {
  cleanup_dot_test
}

# stub_tailscale_state STATE: the app's own binary reports STATE. Empty: not running.
stub_tailscale_state() {
  local binary="$TAILSCALE_APP/Contents/MacOS/Tailscale"
  mkdir -p "$(dirname "$binary")"
  if [[ -n "$1" ]]; then
    printf '#!/bin/bash\necho '\''{"BackendState":"%s"}'\''\n' "$1" >"$binary"
  else
    printf '#!/bin/bash\nexit 1\n' >"$binary"
  fi
  chmod +x "$binary"
}

@test "tailscale needs nothing without the app, when running, or when switched off" {
  local state
  probe_person_step tailscale
  [ "$PERSON_STEP_STATE" = "done" ]
  for state in Running Starting Stopped; do
    stub_tailscale_state "$state"
    probe_person_step tailscale
    [ "$PERSON_STEP_STATE" = "done" ]
  done
}

@test "tailscale opens the app to sign in and the admin console to approve" {
  stub_tailscale_state ""
  probe_person_step tailscale
  [ "$PERSON_STEP_STATE" = pending ]
  stub_tailscale_state NeedsLogin
  probe_person_step tailscale
  [ "$PERSON_STEP_REASON" = "sign in to Tailscale" ]
  component_tailscale_finish_on_desktop

  stub_tailscale_state NeedsMachineAuth
  probe_person_step tailscale
  [ "$PERSON_STEP_REASON" = "approve this Mac in the Tailscale admin console" ]
  component_tailscale_finish_on_desktop
  [ "$(cat "$COMMAND_LOG")" = "open -a $TAILSCALE_APP"$'\n'"open $TAILSCALE_MACHINES_URL" ]
}

@test "pi pending tells a missing ChatGPT login from a check that failed" {
  pi() {
    printf 'pi %s\n' "$*" >>"$COMMAND_LOG"
    echo '{"status":"ready","provider":"openai","authType":"oauth"}'
  }
  probe_person_step pi
  [ "$PERSON_STEP_STATE" = "done" ]
  [ "$(cat "$COMMAND_LOG")" = "pi auth check --provider openai --no-refresh --json" ]
  pi() {
    echo '{"status":"not_ready","reason":"credentials_not_configured"}'
    return 1
  }
  probe_person_step pi
  [ "$PERSON_STEP_STATE" = pending ]
  # An API key is not a ChatGPT login.
  pi() { echo '{"status":"ready","provider":"openai","authType":"api_key"}'; }
  probe_person_step pi
  [ "$PERSON_STEP_STATE" = pending ]
  pi() {
    echo '{"status":"not_ready","reason":"provider_not_found"}'
    return 1
  }
  probe_person_step pi
  [ "$PERSON_STEP_STATE" = unknown ]
}

@test "pi signs in to ChatGPT without a browser over SSH" {
  pi() { printf 'pi %s\n' "$*" >>"$COMMAND_LOG"; }
  component_pi_finish
  SSH_CONNECTION=remote component_pi_finish
  [ "$(cat "$COMMAND_LOG")" = $'pi auth login openai\npi auth login openai --no-browser' ]
}

@test "claude pending tells a missing sign-in from a broken CLI" {
  claude() { echo '{"loggedIn":true}'; }
  probe_person_step claude
  [ "$PERSON_STEP_STATE" = "done" ]
  claude() {
    echo '{"loggedIn":false}'
    return 1
  }
  probe_person_step claude
  [ "$PERSON_STEP_STATE" = pending ]
  claude() { return 1; }
  probe_person_step claude
  [ "$PERSON_STEP_STATE" = unknown ]
}

@test "pi and claude need nothing where they are not installed" {
  # shellcheck disable=SC2123 # no command may be found
  PATH="$DOT_TEST_TMP/no-commands"
  run component_pi_pending
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run component_claude_pending
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  PATH=/usr/bin:/bin
}
