# shellcheck shell=bash
# First-party releases that do not have a package in Arch's official repos.
define_component arch_apps optional "First-party releases for Arch (Claude Code, Codex, and more)" pacman

# shellcheck source=../../platforms/linux/pacman/app-releases.sh
source "$DOT_ROOT/platforms/linux/pacman/app-releases.sh"
# shellcheck source=../../platforms/linux/pacman/desktop-releases.sh
source "$DOT_ROOT/platforms/linux/pacman/desktop-releases.sh"

arch_apps_claude_code() {
  local phase="$1" work failed=0

  if command_exists claude; then
    print_success "Claude Code is installed"
    return 0
  fi
  if [[ "$phase" == check ]]; then
    print_warning "Claude Code is missing; run 'dot init --only arch_apps'"
    return 1
  fi

  # Anthropic's native installer checks the binary against its release
  # manifest and sets up the user-local launcher and native updater.
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-claude.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/install.sh" https://claude.ai/install.sh; then
    print_error "Could not download Anthropic's Claude Code installer"
    failed=1
  elif ! /bin/bash "$work/install.sh" latest </dev/null; then
    print_error "Anthropic's Claude Code installer failed"
    failed=1
  fi
  rm -rf "$work"
  [[ "$failed" -eq 0 ]] || return 1
  if [[ ! -x "$ARCH_APPS_BIN_DIR/claude" ]]; then
    print_error "Claude Code did not install its launcher into ~/.local/bin"
    return 1
  fi
  hash -r
  print_success "Claude Code installed"
}

arch_apps_codex() {
  local phase="$1"

  if command_exists codex; then
    print_success "Codex CLI is installed"
    return 0
  fi
  if [[ "$phase" == check ]] || ! command_exists sfw || ! command_exists pnpm; then
    print_warning "Codex CLI is missing; run 'dot init --only pnpm,arch_apps'"
    return 1
  fi

  # Use a range so pnpm can resolve a stable version old enough for the
  # existing release-age policy, rather than forcing the latest tag.
  if ! sfw pnpm add --global --ignore-scripts '@openai/codex@*'; then
    print_error "Could not install OpenAI's Codex CLI"
    return 1
  fi
  hash -r
  if ! in_pnpm_home "$(type -P codex 2>/dev/null || true)"; then
    print_error "Codex CLI does not resolve from PNPM_HOME after installing @openai/codex"
    return 1
  fi
  print_success "Codex CLI installed"
}

arch_apps_run_phase() {
  local phase="$1" failed=0

  case "$(uname -m)" in
    x86_64) ;;
    *)
      print_warning "The first-party Arch releases in dot support x86_64 only"
      return 1
      ;;
  esac
  arch_apps_claude_code "$phase" || failed=1
  arch_apps_codex "$phase" || failed=1
  arch_apps_cli_releases "$phase" || failed=1
  arch_apps_desktop_releases "$phase" || failed=1
  arch_apps_font_releases "$phase" || failed=1
  return "$failed"
}

component_arch_apps_install() { arch_apps_run_phase install; }
component_arch_apps_check() { arch_apps_run_phase check; }
