# shellcheck shell=bash
# Tools that the Linux package lists lack, installed into ~/.local/bin.
# On Debian and Ubuntu: starship, mise, and uv, with each project's official
# installer, because apt lacks them. Arch Linux packages those three
# (packages/pacman), as Homebrew does on macOS, so on pacman systems this
# installs only git-credential-github-app. Fisher is the fish component's job.
define_component linux_extras optional "Linux tools the package lists lack (git-credential-github-app; starship, mise, uv on apt)" linux

readonly LINUX_EXTRAS_BIN_DIR="$HOME/.local/bin"
readonly STARSHIP_INSTALLER_URL="https://starship.rs/install.sh"
# Each entry is command|installer URL.
LINUX_EXTRAS_TOOLS=(
  "starship|$STARSHIP_INSTALLER_URL"
  "mise|https://mise.run"
  "uv|https://astral.sh/uv/install.sh"
)
readonly LINUX_EXTRAS_TOOLS
# The commands those installers write to ~/.local/bin. uv's also writes uvx.
LINUX_EXTRAS_INSTALLER_COMMANDS=(starship mise uv uvx)
readonly LINUX_EXTRAS_INSTALLER_COMMANDS

# The git-credential-github-app release to install. It has no installer script, so
# linux_extras_install_credential_helper downloads the archive and checks it against
# the release's SHA256SUMS. Devboxes use it as GitHub's credential helper (git.md).
# renovate: datasource=github-releases depName=luxass/git-credential-github-app
readonly GIT_CREDENTIAL_GITHUB_APP_VERSION="v0.1.0"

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

# linux_extras_credential_helper_version: the installed helper's version, or nothing.
linux_extras_credential_helper_version() {
  [[ -x "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app" ]] || return 0
  "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app" version 2>/dev/null || true
}

# linux_extras_install_credential_helper: install the pinned release unless it is already there.
linux_extras_install_credential_helper() {
  local version="$GIT_CREDENTIAL_GITHUB_APP_VERSION" arch archive base work status=0

  if [[ "$(linux_extras_credential_helper_version)" == "$version" ]]; then
    print_success "git-credential-github-app $version"
    return 0
  fi
  case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64 | arm64) arch=arm64 ;;
    *)
      print_error "git-credential-github-app has no release for $(uname -m)"
      return 1
      ;;
  esac
  archive="git-credential-github-app_${version}_linux_${arch}.tar.gz"
  base="https://github.com/luxass/git-credential-github-app/releases/download/$version"
  print_info "Installing git-credential-github-app $version into $(pretty_path "$LINUX_EXTRAS_BIN_DIR")"

  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-linux-extras.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/$archive" "$base/$archive" \
    || ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/SHA256SUMS" "$base/SHA256SUMS"; then
    print_error "Failed to download git-credential-github-app $version"
    status=1
  elif ! (cd "$work" && grep -F "  ./$archive" SHA256SUMS | sha256sum --check --status); then
    print_error "git-credential-github-app $version does not match its SHA256SUMS"
    status=1
  elif ! tar -xzf "$work/$archive" -C "$work" \
    || ! install -m 0755 "$work/git-credential-github-app" "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app"; then
    print_error "Failed to install git-credential-github-app $version"
    status=1
  else
    print_success "git-credential-github-app $version installed"
  fi
  rm -rf "$work"
  return "$status"
}

# linux_extras_uses_installers: starship, mise, and uv come from their
# installers here. pacman systems install them from packages/pacman.
linux_extras_uses_installers() {
  [[ "$DOT_PACKAGE_MANAGER" != pacman ]]
}

# linux_extras_warn_shadowing_copies: on a pacman system, warn about each copy
# in ~/.local/bin that the installers write, such as one an earlier dot
# installed there. PATH puts ~/.local/bin first, so the copy hides pacman's,
# and nothing updates it. dot cannot tell who installed it, so it never deletes it.
linux_extras_warn_shadowing_copies() {
  local command path

  for command in "${LINUX_EXTRAS_INSTALLER_COMMANDS[@]}"; do
    path="$LINUX_EXTRAS_BIN_DIR/$command"
    [[ -e "$path" || -L "$path" ]] || continue
    print_warning "$(pretty_path "$path") comes before pacman's $command on PATH, and nothing updates it. If an earlier dot installed it, remove it: rm $(pretty_path "$path")"
  done
}

component_linux_extras_install() {
  local entry command url path failed=0

  mkdir -p "$LINUX_EXTRAS_BIN_DIR" || return 1
  if linux_extras_uses_installers; then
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
  else
    linux_extras_warn_shadowing_copies
  fi
  linux_extras_install_credential_helper || failed=1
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

# Upgrade each tool the way its project supports. Missing tools are installed.
component_linux_extras_update() {
  local current latest failed=0

  component_linux_extras_install || failed=1
  # pacman upgrades starship, mise, and uv with the rest of the system.
  linux_extras_uses_installers || return "$failed"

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

component_linux_extras_check() {
  local entry command path failed=0

  if linux_extras_uses_installers; then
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
  else
    linux_extras_warn_shadowing_copies
  fi
  if [[ "$(linux_extras_credential_helper_version)" == "$GIT_CREDENTIAL_GITHUB_APP_VERSION" ]]; then
    print_success "git-credential-github-app $GIT_CREDENTIAL_GITHUB_APP_VERSION"
  else
    print_warning "git-credential-github-app $GIT_CREDENTIAL_GITHUB_APP_VERSION is missing; run 'dot init --only linux_extras'"
    failed=1
  fi
  return "$failed"
}
