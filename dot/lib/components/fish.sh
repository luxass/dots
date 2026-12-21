# shellcheck shell=bash
# Fish as the login shell, plus Fisher plugins from the tracked fish_plugins
# file. conf.d/fisher.fish points fisher_path outside the repo.
define_component fish optional "Fish shell and plugins"

readonly FISH_PLUGINS_FILE="$HOME/.config/fish/fish_plugins"
# Fisher on Debian and Ubuntu: apt has no package for it, so dot downloads this
# pinned release. Homebrew provides it on macOS, and packages/pacman on Arch Linux.
# renovate: datasource=github-tags depName=jorgebucaran/fisher
readonly FISHER_RELEASE_VERSION="4.4.8"
readonly FISHER_RELEASE_URL="https://raw.githubusercontent.com/jorgebucaran/fisher/$FISHER_RELEASE_VERSION/functions/fisher.fish"

fish_setup() {
  local fish login_shell

  fish="$(command -v fish 2>/dev/null)" || {
    print_error "Fish is not installed"
    return 1
  }

  if ! grep -qxF "$fish" /etc/shells; then
    print_info "Adding $fish to /etc/shells"
    printf '%s\n' "$fish" | run_as_root tee -a /etc/shells >/dev/null || return 1
  fi

  # same_path: on merged-/usr systems /bin/fish and /usr/bin/fish are one file.
  login_shell="$(login_shell_of_current_user)"
  if same_path "$login_shell" "$fish"; then
    print_success "Fish is the login shell"
  else
    print_info "Setting Fish as the login shell"
    if is_macos; then
      chsh -s "$fish" || return 1
    else
      # chsh asks for the account password; sudo avoids it on passwordless-sudo VMs.
      run_as_root chsh -s "$fish" "$(id -un)" || return 1
    fi
    print_success "Fish is the login shell; log in again to use it"
  fi
}

# Fisher is a Fish function (from Homebrew on macOS), not a command on PATH.
fish_has_fisher() {
  command_exists fish && fish -c 'functions -q fisher' 2>/dev/null
}

# The Linux Fisher function file. conf.d/fisher.fish puts this directory on
# fish_function_path. Fisher does not manage this file, like Homebrew's copy on
# macOS, so `fisher update` neither removes it nor adds Fisher to fish_plugins.
fish_fisher_file() {
  printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/fisher/functions/fisher.fish"
}

# fish_remove_downloaded_fisher: on Arch Linux, delete the fisher.fish that an
# earlier dot downloaded. It comes first on fish_function_path, so it would hide
# pacman's copy. Only dot writes that file: fish_plugins never lists Fisher.
fish_remove_downloaded_fisher() {
  local file

  file="$(fish_fisher_file)"
  [[ -f "$file" ]] || return 0
  print_info "Removing the downloaded $(pretty_path "$file"); Fisher comes from pacman"
  rm -f "$file"
}

# fish_install_fisher: on Debian and Ubuntu, install the pinned fisher.fish
# when it is missing or another version.
fish_install_fisher() {
  local file temp_file

  is_linux || return 0
  if [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    fish_remove_downloaded_fisher
    return
  fi
  file="$(fish_fisher_file)"
  if fish_has_fisher && [[ "$(fish -c 'fisher --version' 2>/dev/null)" == *" $FISHER_RELEASE_VERSION" ]]; then
    print_verbose "Fisher $FISHER_RELEASE_VERSION is installed"
    return 0
  fi

  print_info "Installing Fisher $FISHER_RELEASE_VERSION"
  mkdir -p "${file%/*}" || return 1
  temp_file="$(mktemp "$file.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$temp_file" "$FISHER_RELEASE_URL" \
    || ! grep -q '^function fisher' "$temp_file" || ! mv "$temp_file" "$file"; then
    rm -f "$temp_file"
    print_error "Failed to download Fisher $FISHER_RELEASE_VERSION"
    return 1
  fi
  print_success "Fisher $FISHER_RELEASE_VERSION installed"
}

fish_plugins_wanted() {
  grep -Ev '^[[:space:]]*(#|$)' "$FISH_PLUGINS_FILE"
}

# fish_plugin_names: read plugin entries on stdin and print their names the
# way Fisher compares them: without a version such as @v1, in lowercase, sorted.
fish_plugin_names() {
  sed 's/@.*$//' | tr '[:upper:]' '[:lower:]' | sort -u
}

# fish_plugins_missing: plugins listed in fish_plugins that are not installed.
fish_plugins_missing() {
  comm -23 \
    <(fish_plugins_wanted | fish_plugin_names) \
    <(fish -c 'fisher list' 2>/dev/null | fish_plugin_names)
}

fish_install_plugins() {
  local missing

  [[ -f "$FISH_PLUGINS_FILE" ]] || return 0
  fish_has_fisher || {
    print_error "Fisher is missing; it comes from the package list ('dot init --only packages')"
    return 1
  }

  missing="$(fish_plugins_missing)"
  if [[ -z "$missing" ]]; then
    print_verbose "Fish plugins are installed"
    return 0
  fi
  print_info "Installing Fish plugins: $(paste -sd ' ' - <<<"$missing")"
  # Fisher reads plugin names from non-terminal stdin. Ansible keeps that pipe open.
  fish -c 'fisher update' </dev/null >/dev/null || {
    print_error "Failed to install Fish plugins"
    return 1
  }
  print_success "Fish plugins installed"
}

# Install missing plugins, update the rest, and remove unlisted ones.
fish_update_plugins() {
  [[ -f "$FISH_PLUGINS_FILE" ]] || return 0
  if ! fish_has_fisher; then
    print_warning "Fisher is missing; Fish plugins were not updated. Run 'dot init --only packages,fish'"
    return 0
  fi
  print_info "Updating Fish plugins"
  fish -c 'fisher update' </dev/null >/dev/null || {
    print_error "Failed to update Fish plugins"
    return 1
  }
}

component_fish_install() {
  fish_setup || return 1
  fish_install_fisher || return 1
  fish_install_plugins
}

component_fish_update() {
  fish_install_fisher || return 1
  fish_update_plugins
}

component_fish_check() {
  local missing

  [[ -f "$FISH_PLUGINS_FILE" ]] || return 0
  if ! fish_has_fisher; then
    print_error "Fisher is missing; run 'dot init --only packages,fish'"
    return 1
  fi

  missing="$(fish_plugins_missing)"
  if [[ -n "$missing" ]]; then
    print_error "Fish plugins not installed: $(paste -sd ' ' - <<<"$missing"); run 'dot init --only fish'"
    return 1
  fi
  print_success "Fish plugins"
}
