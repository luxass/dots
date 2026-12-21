# shellcheck shell=bash
readonly STARSHIP_INSTALLER_URL="https://starship.rs/install.sh"
# Each entry is command|installer URL.
LINUX_EXTRAS_TOOLS=(
  "starship|$STARSHIP_INSTALLER_URL"
  "mise|https://mise.run"
  "uv|https://astral.sh/uv/install.sh"
)
readonly LINUX_EXTRAS_TOOLS

# linux_extras_run_installer COMMAND URL: download an installer to a temporary
# file, then run it, so a partial download never runs. Installers write to
# ~/.local/bin and must not edit shell configuration, which Stow tracks.
linux_extras_run_installer() {
  local command="$1" url="$2" work status=0

  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-linux-extras.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/install.sh" "$url"; then
    print_error "Failed to download the $command installer from $url"
    rm -rf "$work"
    return 1
  fi
  case "$command" in
    starship) sh "$work/install.sh" --yes --bin-dir "$LINUX_EXTRAS_BIN_DIR" >/dev/null || status=1 ;;
    mise) MISE_INSTALL_PATH="$LINUX_EXTRAS_BIN_DIR/mise" sh "$work/install.sh" >/dev/null || status=1 ;;
    uv) UV_INSTALL_DIR="$LINUX_EXTRAS_BIN_DIR" UV_NO_MODIFY_PATH=1 sh "$work/install.sh" >/dev/null || status=1 ;;
    *)
      print_error "No installer settings for $command"
      status=1
      ;;
  esac
  rm -rf "$work"
  return "$status"
}

linux_extras_tool_path() {
  command -v "$1" 2>/dev/null || true
}

linux_apt_tools_install() {
  local entry command url path failed=0

  for entry in "${LINUX_EXTRAS_TOOLS[@]}"; do
    command="${entry%%|*}"
    url="${entry#*|}"
    path="$(linux_extras_tool_path "$command")"
    if [[ -n "$path" ]]; then
      print_success "$command ($(pretty_path "$path"))"
      continue
    fi
    print_info "Installing $command into $(pretty_path "$LINUX_EXTRAS_BIN_DIR")"
    if linux_extras_run_installer "$command" "$url" && hash -r && command_exists "$command"; then
      print_success "$command installed"
    else
      print_error "Failed to install $command"
      failed=1
    fi
  done
  return "$failed"
}

# starship_latest_version: the newest release on GitHub, without the v.
# awk reads the whole response: exiting at the first match would close the pipe
# while curl still writes, and curl's write error fails the pipeline under pipefail.
starship_latest_version() {
  curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 5 --max-time 20 \
    https://api.github.com/repos/starship/starship/releases/latest \
    | awk -F'"' '$2 == "tag_name" && !found { sub(/^v/, "", $4); print $4; found = 1 }'
}

linux_apt_tools_update() {
  local current latest failed=0

  if [[ "$(linux_extras_tool_path mise)" == "$LINUX_EXTRAS_BIN_DIR/mise" ]]; then
    print_info "Updating mise"
    mise self-update --yes >/dev/null || {
      print_error "Failed to update mise"
      failed=1
    }
  fi
  if [[ "$(linux_extras_tool_path uv)" == "$LINUX_EXTRAS_BIN_DIR/uv" ]]; then
    print_info "Updating uv"
    uv self update >/dev/null || {
      print_error "Failed to update uv"
      failed=1
    }
  fi
  if [[ "$(linux_extras_tool_path starship)" == "$LINUX_EXTRAS_BIN_DIR/starship" ]]; then
    current="$(starship --version 2>/dev/null | awk 'NR == 1 { print $2 }')"
    latest="$(starship_latest_version || true)"
    if [[ ! "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      print_warning "Could not check for a starship update"
    elif [[ "$current" == "$latest" ]]; then
      print_success "starship $current is current"
    else
      print_info "Updating starship $current -> $latest"
      linux_extras_run_installer starship "$STARSHIP_INSTALLER_URL" || {
        print_error "Failed to update starship"
        failed=1
      }
    fi
  fi
  return "$failed"
}

linux_apt_tools_check() {
  local entry command path failed=0

  for entry in "${LINUX_EXTRAS_TOOLS[@]}"; do
    command="${entry%%|*}"
    path="$(linux_extras_tool_path "$command")"
    if [[ -z "$path" ]]; then
      print_warning "$command is missing; run 'dot init --only linux_extras'"
      failed=1
    else
      print_success "$command ($(pretty_path "$path"))"
    fi
  done
  return "$failed"
}
