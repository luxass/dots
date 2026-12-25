# shellcheck shell=bash
# OpenAI publishes a signed pacman repository for the ChatGPT desktop app.
define_component chatgpt optional "ChatGPT desktop app (OpenAI's signed pacman repository)" pacman

readonly CHATGPT_ARCH_INSTALLER_URL="https://persistent.oaistatic.com/codex-app-prod/linux/install-arch.sh"
# This script runs as root. Review the URL, fingerprint checks, and pacman
# commands before updating its digest. OpenAI changes it when releases rotate.
readonly CHATGPT_ARCH_INSTALLER_SHA256="b3349060de2503c590b252fe7244602dc19fe880f7eeeeb17903d8a07684892d"

chatgpt_arch_installed() { pacman -Qq chatgpt-bin >/dev/null 2>&1; }

chatgpt_arch_bootstrap() {
  local work actual failed=0

  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-chatgpt.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/install-arch.sh" "$CHATGPT_ARCH_INSTALLER_URL"; then
    print_error "Could not download OpenAI's ChatGPT installer"
    failed=1
  elif ! actual="$(sha256_digest "$work/install-arch.sh")" || [[ "${actual%% *}" != "$CHATGPT_ARCH_INSTALLER_SHA256" ]]; then
    print_error "OpenAI's ChatGPT installer changed; review it and update CHATGPT_ARCH_INSTALLER_SHA256 before running it"
    failed=1
  elif ! run_as_root /bin/bash "$work/install-arch.sh" || ! chatgpt_arch_installed; then
    print_error "ChatGPT was not installed from OpenAI's repository"
    failed=1
  else
    print_success "ChatGPT installed; pacman manages its updates"
  fi
  rm -rf "$work"
  return "$failed"
}

component_chatgpt_install() {
  if chatgpt_arch_installed; then
    print_success "ChatGPT is installed"
    return 0
  fi
  root_allowed "Install ChatGPT from OpenAI's pacman repository" || return 1
  if [[ ! -t 0 ]]; then
    print_warning "ChatGPT's repository installer needs an interactive terminal; run 'dot init --only chatgpt' locally"
    return 1
  fi
  chatgpt_arch_bootstrap
}

component_chatgpt_check() {
  if chatgpt_arch_installed; then
    print_success "ChatGPT is installed"
  else
    print_warning "ChatGPT is missing; run 'dot init --only chatgpt' locally"
    return 1
  fi
}
