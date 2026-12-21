# shellcheck shell=bash
# Platform detection: which OS dot runs on and which package manager it uses.
#   DOT_OS               darwin, linux, or unknown
#   DOT_DISTRO           the os-release ID on Linux (for example ubuntu), else empty
#   DOT_PACKAGE_MANAGER  brew on macOS, apt on Debian and Ubuntu, pacman on Arch Linux
#                        and distributions built on it (such as EndeavourOS), else empty
# Components name the OS they run on (define_component in component-registry.sh).

DOT_OS=unknown
DOT_DISTRO=""
DOT_PACKAGE_MANAGER=""

# os_release_field FILE KEY: print one os-release value without quotes. The
# file is read with awk, never sourced, so it cannot run code.
os_release_field() {
  [[ -r "$1" ]] || return 0
  awk -F= -v key="$2" '
    $1 == key {
      value = substr($0, length(key) + 2)
      gsub(/^["'\'']|["'\'']$/, "", value)
      print value
      exit
    }
  ' "$1"
}

# detect_platform [KERNEL] [OS_RELEASE_FILE]: set DOT_OS, DOT_DISTRO, and
# DOT_PACKAGE_MANAGER. Tests pass a fake kernel name and os-release file.
detect_platform() {
  local kernel="${1:-$(uname -s)}" os_release="${2:-/etc/os-release}" ids

  DOT_OS=unknown
  DOT_DISTRO=""
  DOT_PACKAGE_MANAGER=""
  case "$kernel" in
    Darwin)
      DOT_OS=darwin
      DOT_PACKAGE_MANAGER=brew
      ;;
    Linux)
      DOT_OS=linux
      DOT_DISTRO="$(os_release_field "$os_release" ID)"
      ids=" $DOT_DISTRO $(os_release_field "$os_release" ID_LIKE) "
      case "$ids" in
        *" ubuntu "* | *" debian "*) DOT_PACKAGE_MANAGER=apt ;;
        # EndeavourOS and other Arch derivatives say ID_LIKE=arch.
        *" arch "*) DOT_PACKAGE_MANAGER=pacman ;;
      esac
      ;;
  esac
}

is_macos() { [[ "$DOT_OS" == darwin ]]; }

is_linux() { [[ "$DOT_OS" == linux ]]; }

# sfw ARGS...: on devboxes with an egress firewall (infra/exe-dev), Socket Firewall runs under
# the egress-direct group, which the firewall lets out directly, because sfw fetches packages
# itself and cannot use the devbox's proxy. Only defined there; elsewhere `sfw` is the command.
# An sfw function that already exists, such as a test stub, stays in place.
if ! declare -F sfw >/dev/null && [[ "$(uname -s)" == Linux ]] && id -nG "$(id -un)" 2>/dev/null | tr ' ' '\n' | grep -qx egress-direct; then
  sfw() {
    local arg quoted=""
    # sg runs a /bin/sh command line, so quote every argument for sh.
    for arg in "$@"; do
      quoted+=" '${arg//\'/\'\\\'\'}'"
    done
    sg egress-direct -c "exec sfw$quoted"
  }
fi

# platform_label: a short name for messages, such as "macOS" or "ubuntu".
platform_label() {
  case "$DOT_OS" in
    darwin) printf 'macOS\n' ;;
    linux) printf '%s\n' "${DOT_DISTRO:-Linux}" ;;
    *) printf 'this system\n' ;;
  esac
}

# DOT_NO_ROOT: set by --no-root. dot then never runs sudo: a step that needs
# root fails and names what needs it. For callers that cannot answer a sudo
# prompt, such as Ansible, which does those steps as root first.
DOT_NO_ROOT="${DOT_NO_ROOT:-false}"

# root_allowed WHAT: dot runs as root, or may use sudo for WHAT.
root_allowed() {
  if [[ "$(id -u)" -eq 0 || "$DOT_NO_ROOT" != true ]]; then
    return 0
  fi
  print_error "$1 needs root, and --no-root forbids sudo; do it as root first, or run dot without --no-root"
  return 1
}

# run_as_root COMMAND...: run a command as root, through sudo unless dot
# already runs as root (as in a container).
run_as_root() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  elif ! root_allowed "Running '$*'"; then
    return 1
  elif command_exists sudo; then
    sudo "$@"
  else
    print_error "Running '$1' needs root, and sudo is missing"
    return 1
  fi
}

# sha256_digest [FILE...]: SHA-256 in shasum's "<digest>  <name>" format.
# macOS has shasum; minimal Ubuntu images have only sha256sum.
sha256_digest() {
  if command_exists sha256sum; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

# login_shell_of_current_user: print the login shell from the user database.
login_shell_of_current_user() {
  if is_macos; then
    dscl . -read "$HOME" UserShell 2>/dev/null | awk '{ print $2 }'
  else
    getent passwd "$(id -un)" | cut -d: -f7
  fi
}

detect_platform
