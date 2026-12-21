# shellcheck shell=bash
# Homebrew installs both on macOS (packages/bundle).
define_component onepassword optional "1Password CLI and desktop app" linux

# 1Password's signing key for the app tarball and op.
readonly ONEPASSWORD_SIGNING_KEY="3FEF9748469ADBE15DA7CA80AC2D62742012EA22"
readonly ONEPASSWORD_KEY_URL="https://downloads.1password.com/linux/keys/1password.asc"

# shellcheck source=../../platforms/linux/pacman/onepassword.sh
source "$DOT_ROOT/platforms/linux/pacman/onepassword.sh"
# shellcheck source=../../platforms/linux/apt/onepassword.sh
source "$DOT_ROOT/platforms/linux/apt/onepassword.sh"

onepassword_packages() {
  printf '%s\n' 1password-cli 1password
}

component_onepassword_install() {
  case "$DOT_PACKAGE_MANAGER" in
    apt) onepassword_apt_install ;;
    pacman) onepassword_pacman_install ;;
    *)
      print_error "1Password requires apt or pacman on Linux"
      return 1
      ;;
  esac
}

component_onepassword_check() {
  case "$DOT_PACKAGE_MANAGER" in
    apt) onepassword_apt_check ;;
    pacman)
      onepassword_pacman_check || return 1
      op --version >/dev/null || {
        print_error "Cannot run op --version"
        return 1
      }
      ;;
    *)
      print_error "1Password requires apt or pacman on Linux"
      return 1
      ;;
  esac
}
