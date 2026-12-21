# shellcheck shell=bash
# Homebrew installs both on macOS (packages/bundle).
define_component onepassword optional "1Password (CLI, and the app on desktops)" linux

# shellcheck source=../../platforms/linux/pacman/onepassword.sh
source "$DOT_ROOT/platforms/linux/pacman/onepassword.sh"

component_onepassword_install() {
  if [[ "$DOT_PACKAGE_MANAGER" != pacman ]]; then
    print_verbose "dot installs 1Password on Linux only on Arch Linux"
    return 0
  fi
  onepassword_pacman_install
}

component_onepassword_check() {
  [[ "$DOT_PACKAGE_MANAGER" == pacman ]] || return 0
  onepassword_pacman_check
}
