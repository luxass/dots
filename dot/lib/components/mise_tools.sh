# shellcheck shell=bash
# Command-line tools that mise installs the same way on every OS. The list is
# stow/mise/.config/mise/config.toml, which Stow links as mise's global config.
define_component mise_tools optional "Shared command-line tools (mise)"

# The command that each tool in the list provides.
MISE_TOOL_COMMANDS=(claude cloudflared codex cosign zizmor git-credential-manager actioneer agent-repos)
readonly MISE_TOOL_COMMANDS

# mise_global COMMAND...: run mise from HOME, so a project's mise.toml in the
# current directory adds nothing.
mise_global() { mise -C "$HOME" "$@"; }

mise_tools_require_mise() {
  command_exists mise && return 0
  print_error "mise is missing; run 'dot init --only packages,linux_extras'"
  return 1
}

# mise_tools_warn_shadowing_copies: name copies in the directories that come
# before mise's on PATH. dot cannot tell who installed one, so it never deletes it.
mise_tools_warn_shadowing_copies() {
  local command path

  for command in "${MISE_TOOL_COMMANDS[@]}"; do
    for path in "$PNPM_HOME/bin/$command" "$HOME/.local/bin/$command"; do
      [[ -e "$path" || -L "$path" ]] || continue
      print_warning "$(pretty_path "$path") can hide mise's $command. If you do not need that copy, remove it"
    done
  done
}

component_mise_tools_install() {
  mise_tools_require_mise || return 1
  if ! mise_global install --yes; then
    print_error "mise could not install every shared tool"
    return 1
  fi
  print_success "Shared mise tools are installed"
  mise_tools_warn_shadowing_copies
}

component_mise_tools_update() {
  component_mise_tools_install || return 1
  if ! mise_global upgrade --yes; then
    print_error "mise could not upgrade every shared tool"
    return 1
  fi
  print_success "Shared mise tools are up to date"
}

component_mise_tools_check() {
  local command failed=0

  mise_tools_require_mise || return 1
  for command in "${MISE_TOOL_COMMANDS[@]}"; do
    if mise_global which "$command" >/dev/null 2>&1; then
      print_success "$command"
    else
      print_warning "$command is missing; run 'dot init --only stow,mise_tools'"
      failed=1
    fi
  done
  mise_tools_warn_shadowing_copies
  return "$failed"
}
