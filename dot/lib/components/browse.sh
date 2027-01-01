# shellcheck shell=bash
# browse: lets agents use the signed-in Chrome through an MCP server and a Chrome extension.
# Dot installs the binary only when it is missing. browse updates itself.
define_component browse optional "browse (agent access to Chrome)"

readonly BROWSE_INSTALL_URL="https://opencode.ai/browse/install"
# The hint is shown by doctor until a Chrome profile is paired.
readonly BROWSE_PAIR_HINT="pair Chrome: browse install --agent none --no-modify-path"

# browse_run_installer: download the official installer to a file, then run it with
# --no-setup. Without --no-setup it runs `browse install`, which edits every agent's
# config and waits for the browser. Pi's MCP entry is tracked in the repo instead.
browse_run_installer() {
  local tmp failed=0

  tmp="$(mktemp -d "${TMPDIR:-/tmp}/dot-browse.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL "$BROWSE_INSTALL_URL" -o "$tmp/install.sh"; then
    print_error "Failed to download the browse installer"
    failed=1
  elif ! env -u XDG_BIN_HOME /bin/bash "$tmp/install.sh" --no-setup </dev/null; then
    print_error "Failed to install browse"
    failed=1
  fi
  rm -rf "$tmp"
  return "$failed"
}

# Where the installer puts browse. Only this one counts: another program named
# browse can be on PATH (Ubuntu ships one).
readonly BROWSE_BIN="$HOME/.local/bin/browse"

# browse_has_paired_browser: succeed when at least one browser profile is paired.
browse_has_paired_browser() {
  local paired
  paired="$("$BROWSE_BIN" pair --list 2>/dev/null)" || return 1
  [[ -n "$paired" && "$paired" != "No paired browsers"* ]]
}

# There is no update step: browse replaces its own binary, so `dot update`
# runs this install, which only acts when browse is missing.
component_browse_install() {
  if [[ -x "$BROWSE_BIN" ]]; then
    print_success "browse is already installed"
    return 0
  fi

  print_info "Installing browse (stable channel, into ~/.local/bin)"
  browse_run_installer || return 1
  if [[ ! -x "$BROWSE_BIN" ]]; then
    print_error "browse installation is incomplete; expected $(pretty_path "$BROWSE_BIN")"
    return 1
  fi
  print_success "browse installed"
}

component_browse_check() {
  if [[ ! -x "$BROWSE_BIN" ]]; then
    print_error "browse is missing; run 'dot init --only browse'"
    return 1
  fi
  "$BROWSE_BIN" --version || return 1
  if browse_has_paired_browser; then
    print_success "browse is paired with a browser"
  else
    print_warning "browse has no paired browser; $BROWSE_PAIR_HINT"
  fi
}

component_browse_pending() {
  local paired

  [[ -x "$BROWSE_BIN" ]] || return 0
  paired="$(run_with_time_limit 10 "$BROWSE_BIN" pair --list 2>/dev/null)" || return 1
  if [[ -z "$paired" || "$paired" == "No paired browsers"* ]]; then
    printf 'add the browse extension to Chrome and pair it\n'
  fi
}

# Opens the extension's page and waits. --agent none keeps it out of agent configs.
component_browse_finish_on_desktop() {
  "$BROWSE_BIN" install --agent none --no-modify-path
}
