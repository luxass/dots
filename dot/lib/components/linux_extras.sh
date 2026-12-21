# shellcheck shell=bash
# Tools that the Linux package lists lack, installed into ~/.local/bin.
# On Debian and Ubuntu: starship, mise, and uv, with each project's official
# installer, because apt lacks them. Arch Linux packages those three
# (packages/pacman), as Homebrew does on macOS, so on pacman systems this
# installs only git-credential-github-app. Fisher is the fish component's job.
define_component linux_extras optional "Linux tools the package lists lack (git-credential-github-app; starship, mise, uv on apt)" linux

readonly LINUX_EXTRAS_BIN_DIR="$HOME/.local/bin"

# shellcheck source=../../platforms/linux/git-credential-helper.sh
source "$DOT_ROOT/platforms/linux/git-credential-helper.sh"
# shellcheck source=../../platforms/linux/apt/tools.sh
source "$DOT_ROOT/platforms/linux/apt/tools.sh"

# The commands those installers write to ~/.local/bin. uv's also writes uvx.
LINUX_EXTRAS_INSTALLER_COMMANDS=(starship mise uv uvx)
readonly LINUX_EXTRAS_INSTALLER_COMMANDS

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
  local failed=0
  mkdir -p "$LINUX_EXTRAS_BIN_DIR" || return 1
  case "$DOT_PACKAGE_MANAGER" in
    apt) linux_apt_tools_install || failed=1 ;;
    pacman) linux_extras_warn_shadowing_copies ;;
    *) package_manager_require || return 1 ;;
  esac
  linux_extras_install_credential_helper || failed=1
  return "$failed"
}

component_linux_extras_update() {
  local failed=0
  component_linux_extras_install || failed=1
  if [[ "$DOT_PACKAGE_MANAGER" == apt ]]; then
    linux_apt_tools_update || failed=1
  fi
  return "$failed"
}

component_linux_extras_check() {
  local failed=0
  case "$DOT_PACKAGE_MANAGER" in
    apt) linux_apt_tools_check || failed=1 ;;
    pacman) linux_extras_warn_shadowing_copies ;;
    *) package_manager_require || return 1 ;;
  esac
  if [[ "$(linux_extras_credential_helper_version)" == "$GIT_CREDENTIAL_GITHUB_APP_VERSION" ]]; then
    print_success "git-credential-github-app $GIT_CREDENTIAL_GITHUB_APP_VERSION"
  else
    print_warning "git-credential-github-app $GIT_CREDENTIAL_GITHUB_APP_VERSION is missing; run 'dot init --only linux_extras'"
    failed=1
  fi
  return "$failed"
}
