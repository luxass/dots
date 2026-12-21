# shellcheck shell=bash
# Part of the rex component (rex.sh sources this file): Rex on Linux.
# Superlogical's installer adds its signed package repository to apt or pacman,
# then installs rex. On apt it pins rex against Ubuntu's unrelated Perl package.
# On pacman it runs a full upgrade (pacman -Syu) with the install, as Arch requires.
# The system package manager owns Rex's updates from then on.
# Configuration skips everything that needs the macOS app.

readonly REX_LINUX_INSTALLER_URL="https://pkgs.superlogical.com/rex/install.sh"
# The snapshot channel matches the Bleeding Edge appcast that macOS uses.
readonly REX_LINUX_CHANNEL="snapshot"

# rex_version_line CLI: the first line of `rex version`, such as
# "rex 0.1.0-preview.22". Run from / so Ubuntu's Perl rex, which reads a
# Rexfile from the current directory, finds none.
rex_version_line() {
  local output

  output="$(cd / && "$1" version </dev/null 2>/dev/null)" || true
  output="${output%%$'\n'*}"
  [[ "$output" =~ ^rex\ [0-9] ]] || return 1
  printf '%s\n' "$output"
}

# rex_is_superlogical CLI: the CLI is Superlogical's Rex, not Ubuntu's
# unrelated Perl package that is also named rex, "(R)?ex". For the packaged
# /usr/bin/rex, dpkg names the maintainer, so the Perl rex never runs.
rex_is_superlogical() {
  local cli="$1" maintainer

  case "$cli" in
    /usr/bin/rex | /bin/rex)
      if command_exists dpkg-query; then
        # shellcheck disable=SC2016 # a dpkg-query format, not a shell expansion
        maintainer="$(dpkg-query -W -f '${Maintainer}' rex 2>/dev/null || true)"
        case "$maintainer" in
          *[Ss]uperlogical*) return 0 ;;
          ?*) return 1 ;;
        esac
      fi
      ;;
  esac
  rex_version_line "$cli" >/dev/null
}

# rex_linux_cli: print Superlogical's rex from REX_BIN_DIR or PATH.
rex_linux_cli() {
  local cli

  if [[ -n "${REX_BIN_DIR:-}" && -x "${REX_BIN_DIR}/rex" ]]; then
    cli="${REX_BIN_DIR}/rex"
  else
    cli="$(type -P rex)" || return 1
  fi
  rex_is_superlogical "$cli" || return 1
  printf '%s\n' "$cli"
}

rex_linux_version() {
  rex_version_line "$1" || printf 'unknown version\n'
}

# rex_run_linux_installer: download Superlogical's installer into a new
# temporary directory, run it for the snapshot channel, and delete it. The
# installer uses sudo itself for the package repository and package.
rex_run_linux_installer() {
  local work status=1

  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-rex.XXXXXX")" || return 1
  print_info "Downloading $REX_LINUX_INSTALLER_URL"
  if ! curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 60 \
    -o "$work/install.sh" "$REX_LINUX_INSTALLER_URL"; then
    print_error "Failed to download the Rex installer"
  elif [[ "$(head -n 1 "$work/install.sh")" != '#!'*sh ]]; then
    print_error "The Rex installer is not a shell script; not running it"
  elif ! sh "$work/install.sh" --channel "$REX_LINUX_CHANNEL"; then
    print_error "The Rex installer failed; see its output above"
  else
    status=0
  fi
  rm -rf "$work"
  return "$status"
}

# Install Rex on Linux when Superlogical's rex is missing. The system package
# manager owns updates.
rex_install_linux() {
  local cli

  if cli="$(rex_linux_cli)"; then
    print_success "Rex is installed ($(rex_linux_version "$cli"))"
    return 0
  fi
  if [[ "$DOT_PACKAGE_MANAGER" != apt && "$DOT_PACKAGE_MANAGER" != pacman ]]; then
    print_warning "Dot installs Rex on Linux only through apt or pacman. Installation guide: $REX_INSTALLATION_URL"
    return 0
  fi
  if command_exists rex; then
    print_info "The rex on PATH is not Superlogical's Rex (Ubuntu's Perl (R)?ex has the same name); the installer replaces it"
  fi
  # The installer runs sudo itself, so check --no-root before it starts.
  root_allowed "Installing Rex" || return 1
  if [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    print_info "On Arch Linux, the Rex installer also upgrades the rest of the system (pacman -Syu)"
  fi
  confirm "Install Rex (snapshot channel) from Superlogical's $(package_manager_label) repository?" y || {
    print_info "Skipping Rex. Installation guide: $REX_INSTALLATION_URL"
    return 0
  }
  rex_run_linux_installer || return 1
  hash -r
  cli="$(rex_linux_cli)" || {
    print_error "The Rex installer finished, but Superlogical's rex is not on PATH"
    return 1
  }
  print_success "Installed Rex ($(rex_linux_version "$cli")); $(package_manager_label) keeps it up to date"
}

# rex_with_user_session COMMAND...: run a command with XDG_RUNTIME_DIR set.
# SSH and su sessions can leave it unset although /run/user/UID exists, and
# systemctl --user needs it to find the user manager.
rex_with_user_session() {
  local runtime_dir="${XDG_RUNTIME_DIR:-}"

  if [[ -z "$runtime_dir" && -d "/run/user/$(id -u)" ]]; then
    runtime_dir="/run/user/$(id -u)"
  fi
  if [[ -n "$runtime_dir" ]]; then
    XDG_RUNTIME_DIR="$runtime_dir" "$@"
  else
    "$@"
  fi
}

rex_systemd_user_ready() {
  command_exists systemctl || return 1
  rex_with_user_session systemctl --user show-environment >/dev/null 2>&1
}

# The units `rex server install` enables for the account.
rex_user_server_installed() {
  local unit

  for unit in rex.socket rex.service; do
    rex_with_user_session systemctl --user is-enabled --quiet "$unit" 2>/dev/null && return 0
  done
  return 1
}

# Older Rex builds lack `rex server install`, and `--help` then prints the
# `rex server` help with status 0, so look for its own usage line.
rex_has_server_install() {
  local help

  help="$("$1" server install --help 2>/dev/null)" || return 1
  grep -q '^ *rex server install' <<<"$help"
}

# Offer `rex server install`, a systemd user server that starts at boot, when
# the account has a systemd user session. It is optional: warn, never fail.
rex_setup_linux_server() {
  local cli="$1"

  if ! rex_systemd_user_ready; then
    print_info "No systemd user session; start a Rex server with 'rex server start'"
    return 0
  fi
  if rex_user_server_installed; then
    print_success "Rex systemd user server is installed"
    return 0
  fi
  if ! rex_has_server_install "$cli"; then
    print_info "This Rex has no 'rex server install'; start a server with 'rex server start'"
    return 0
  fi
  confirm "Install Rex's systemd user server (rex server install)?" y || {
    print_info "Skipping Rex's user server; run 'rex server install' later"
    return 0
  }
  if rex_with_user_session "$cli" server install; then
    print_success "Installed Rex's systemd user server"
  else
    print_warning "rex server install failed; run it yourself to see why"
  fi
}

# rex_configure_linux: check and reload init.lua, then offer the user server,
# terminfo, and agent setup. App preferences and themes need the macOS app.
rex_configure_linux() {
  local cli

  if ! cli="$(rex_linux_cli)"; then
    print_info "Rex is not installed; run 'dot init --only rex' to install it"
    return 0
  fi
  rex_require_valid_config "$cli" || return 1
  rex_reload_config "$cli" || return 1
  rex_setup_linux_server "$cli" || return 1
  rex_setup_terminfo "$cli" || return 1
  rex_setup_agents "$cli" || return 1
}

rex_check_linux() {
  local cli

  if ! cli="$(rex_linux_cli)"; then
    if command_exists rex; then
      print_warning "The rex on PATH is not Superlogical's Rex; run 'dot init --only rex' to install it"
    else
      print_warning "Rex is not installed; run 'dot init --only rex' to install it"
    fi
    return 0
  fi
  rex_require_valid_config "$cli" || return 1
  print_success "Rex CLI and configuration ($(rex_linux_version "$cli"))"

  if rex_systemd_user_ready; then
    if rex_user_server_installed; then
      print_success "Rex systemd user server"
    else
      print_warning "Rex's systemd user server is not installed; run 'dot update --only rex' or 'rex server install'"
    fi
  fi
  rex_check_optional_setup "$cli"
}
