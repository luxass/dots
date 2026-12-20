# shellcheck shell=bash
# dot build-packages: build the pacman packages dot makes itself, without
# installing them. For a caller that installs them as root, such as Ansible,
# which then runs dot --no-root.

cmd_build_packages_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot build-packages DIR

On Arch Linux, build the 1Password packages that are missing or outdated
(the onepassword component) into DIR with makepkg, and print the path of each
package file, one per line. Installs nothing and needs no root: install the
files with pacman -U as root.
EOF
}

cmd_build_packages() {
  if [[ "$#" -ne 1 || ! -d "$1" ]]; then
    print_error "Usage: dot build-packages DIR (an existing directory)"
    return 1
  fi
  if [[ "$DOT_PACKAGE_MANAGER" != pacman ]]; then
    print_error "dot build-packages works only on Arch Linux"
    return 1
  fi
  onepassword_build_outdated "$(cd "$1" && pwd)"
}
