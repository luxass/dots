# shellcheck shell=bash
# browse: lets agents use the signed-in Chrome through an MCP server and a Chrome extension.
# Dot installs the binary only when it is missing. browse updates itself.
define_component browse optional "browse (agent access to Chrome)" darwin

# The hint is shown after install and by doctor until a Chrome profile is paired.
readonly BROWSE_PAIR_HINT="pair Chrome yourself: browse install --agent none --no-modify-path"

# browse_export_path: ~/.local/bin on PATH, after PNPM_HOME/bin (managed-path.sh).
browse_export_path() { export_managed_paths; }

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

# browse_bin: where the installer puts browse. Only this one counts: another
# program named browse can be on PATH (Ubuntu ships one).
browse_bin() { printf '%s/.local/bin/browse\n' "$HOME"; }

# browse_has_paired_browser: succeed when at least one browser profile is paired.
browse_has_paired_browser() {
  local paired
  paired="$("$(browse_bin)" pair --list 2>/dev/null)" || return 1
  [[ -n "$paired" && "$paired" != "No paired browsers"* ]]
}

browse_setup() {
  browse_export_path
  if [[ -x "$(browse_bin)" ]]; then
    print_success "browse is already installed"
    return 0
  fi

  print_info "Installing browse (stable channel, into ~/.local/bin)"
  browse_run_installer || return 1
  hash -r
  if [[ ! -x "$(browse_bin)" ]]; then
    print_error "browse installation is incomplete; expected $(pretty_path "$(browse_bin)")"
    return 1
  fi
  print_success "browse installed ($BROWSE_PAIR_HINT)"
}

browse_check() {
  browse_export_path
  if [[ ! -x "$(browse_bin)" ]]; then
    print_error "browse is missing; run 'dot init --only browse'"
    return 1
  fi
  "$(browse_bin)" --version || return 1
  if browse_has_paired_browser; then
    print_success "browse is paired with a browser"
  else
    print_warning "browse has no paired browser; $BROWSE_PAIR_HINT"
  fi
}

component_browse_install() { browse_setup; }

# browse replaces its own binary; update only installs it when it is missing.
component_browse_update() { browse_setup; }

component_browse_check() { browse_check; }
