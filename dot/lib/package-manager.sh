# shellcheck shell=bash
# Package manager verbs for the package lists: install, upgrade, uninstall,
# and list. Every verb takes a package type (brew or cask on macOS, apt on
# Debian and Ubuntu, pacman on Arch Linux), so commands and components never
# repeat package manager flags. Homebrew's automatic cleanup and autoremove stay
# off for every change dot makes, and dot never runs apt autoremove or purge.
# pacman never refreshes its package lists without a full upgrade (-Syu): Arch
# does not support partial upgrades, so dot never runs pacman -Sy without -u.

# Packages that failed during this run, as "<type>:<name>". See save_failed_packages.
DOT_FAILED_PACKAGES=()

# package_manager_label: Homebrew, apt, or pacman, for messages.
package_manager_label() {
  case "$DOT_PACKAGE_MANAGER" in
    brew) printf 'Homebrew\n' ;;
    apt) printf 'apt\n' ;;
    pacman) printf 'pacman\n' ;;
    *) printf 'package manager\n' ;;
  esac
}

# package_manager_require: the package manager for this platform is usable.
package_manager_require() {
  case "$DOT_PACKAGE_MANAGER" in
    brew) homebrew_require ;;
    apt)
      if command_exists apt-get && command_exists dpkg-query; then
        return 0
      fi
      print_error "apt-get and dpkg-query are missing on $(platform_label)"
      return 1
      ;;
    pacman)
      command_exists pacman && return 0
      print_error "pacman is missing on $(platform_label)"
      return 1
      ;;
    *)
      print_error "No supported package manager on $(platform_label): dot supports Homebrew on macOS, apt on Debian and Ubuntu, and pacman on Arch Linux"
      return 1
      ;;
  esac
}

# apt_get ARGS...: run apt-get as root without interactive prompts.
apt_get() {
  run_as_root env DEBIAN_FRONTEND=noninteractive apt-get "$@"
}

# apt_upgradable_names: print the installed apt packages that have a newer
# version. A simulated upgrade needs no root and prints "Inst NAME ..." lines.
apt_upgradable_names() {
  local simulation

  simulation="$(LC_ALL=C apt-get -s -o Debug::NoLocking=1 upgrade)" || return 1
  awk '$1 == "Inst" { print $2 }' <<<"$simulation"
}

# pacman_is_partial_upgrade ARGS...: the arguments refresh the package lists
# (-y, --refresh) in sync mode (-S, --sync) without upgrading (-u,
# --sysupgrade), in any order or grouping, such as -Sy, -yS, or -S --refresh.
pacman_is_partial_upgrade() {
  local arg sync=false refresh=false upgrade=false

  for arg in "$@"; do
    case "$arg" in
      --sync) sync=true ;;
      --refresh) refresh=true ;;
      --sysupgrade) upgrade=true ;;
      --*) ;;
      -*)
        [[ "$arg" != *S* ]] || sync=true
        [[ "$arg" != *y* ]] || refresh=true
        [[ "$arg" != *u* ]] || upgrade=true
        ;;
    esac
  done
  [[ "$sync" == true && "$refresh" == true && "$upgrade" == false ]]
}

# pacman_as_root ARGS...: run pacman as root. Refuses a partial upgrade.
pacman_as_root() {
  if pacman_is_partial_upgrade "$@"; then
    print_error "Refusing 'pacman $*': refreshing without -u is a partial upgrade"
    return 1
  fi
  run_as_root pacman "$@"
}

# pacman_upgradable_names: print the installed pacman packages that have a
# newer version. checkupdates (pacman-contrib) downloads the package lists into
# a temporary copy of the database, so the answer is current and the system's
# own lists stay as they are: no partial upgrade. It needs no root, but it
# needs fakeroot (base-devel). It prints "NAME OLD -> NEW" lines and exits 0
# with updates, 2 without, and 1 on an error.
# Without them, as before the first dot init, pacman -Qu reads the lists of the
# last refresh and downloads nothing, so its answer may be stale. pacman -Qu
# exits 1 when nothing is upgradable.
pacman_upgradable_names() {
  local names status=0

  if command_exists checkupdates && command_exists fakeroot; then
    names="$(checkupdates --nocolor)" || status=$?
    case "$status" in
      0) awk '{ print $1 }' <<<"$names" ;;
      2) ;;
      *)
        print_error "checkupdates failed with exit status $status"
        return 1
        ;;
    esac
    return 0
  fi

  print_warning "checkupdates (pacman-contrib) or fakeroot is missing; pacman -Qu reads the package lists of the last refresh, so they may be stale"
  names="$(LC_ALL=C pacman -Quq 2>&1)" || status=$?
  if [[ "$status" -eq 1 && -z "$names" ]]; then
    return 0
  fi
  if [[ "$status" -ne 0 || "$names" == *[[:blank:]]* ]]; then
    print_error "pacman -Quq failed (status $status): $names"
    return 1
  fi
  printf '%s\n' "$names"
}

# brew_without_cleanup ARGS...: run brew without its automatic cleanup or autoremove.
brew_without_cleanup() {
  HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_AUTOREMOVE=1 brew "$@"
}

# package_types: print the package types dot manages on this platform, one per line.
package_types() {
  case "$DOT_PACKAGE_MANAGER" in
    brew) printf '%s\n' brew cask ;;
    apt) printf '%s\n' apt ;;
    pacman) printf '%s\n' pacman ;;
  esac
}

package_type_is_supported() {
  case "$DOT_PACKAGE_MANAGER:$1" in
    brew:brew | brew:cask | apt:apt | pacman:pacman) return 0 ;;
    *) return 1 ;;
  esac
}

unknown_package_type() {
  print_error "Unknown package type '$1': expected $(package_types | paste -sd '|' -) on $(platform_label)"
  return 1
}

# package_install TYPE NAME...: install packages of one type. pacman installs
# from the package lists of the last full upgrade (see package_refresh_index)
# and skips packages that are already up to date.
package_install() {
  local package_type="$1"
  shift
  case "$package_type" in
    brew) brew_without_cleanup install --formula "$@" ;;
    cask) brew_without_cleanup install --cask "$@" ;;
    apt) apt_get install -y "$@" ;;
    pacman) pacman_as_root -S --needed --noconfirm "$@" ;;
    *) unknown_package_type "$package_type" ;;
  esac
}

# package_upgrade TYPE NAME...: upgrade installed packages of one type. pacman
# cannot upgrade one package alone without a partial upgrade, so it upgrades
# the whole system, these packages included.
package_upgrade() {
  local package_type="$1"
  shift
  case "$package_type" in
    brew) brew_without_cleanup upgrade --formula "$@" ;;
    cask) brew_without_cleanup upgrade --cask "$@" ;;
    apt) apt_get install -y --only-upgrade "$@" ;;
    pacman)
      print_info "Arch requires a full system upgrade (pacman -Syu)"
      pacman_as_root -Syu --needed --noconfirm "$@"
      ;;
    *) unknown_package_type "$package_type" ;;
  esac
}

# package_uninstall TYPE NAME...: uninstall packages of one type. Dependencies
# that become unused stay installed, and apt keeps configuration files (remove, not purge).
# pacman -R without -s or -n does the same: it keeps dependencies and saves
# changed configuration files as .pacsave.
package_uninstall() {
  local package_type="$1"
  shift
  case "$package_type" in
    brew) brew_without_cleanup uninstall --formula "$@" ;;
    cask) brew_without_cleanup uninstall --cask "$@" ;;
    apt) apt_get remove -y "$@" ;;
    pacman) pacman_as_root -R --noconfirm "$@" ;;
    *) unknown_package_type "$package_type" ;;
  esac
}

# package_installed_names TYPE: print installed package names of one type.
package_installed_names() {
  local statuses

  case "$1" in
    brew) brew list --formula -1 ;;
    cask) brew list --cask -1 ;;
    apt)
      # Captured first, so a failed dpkg-query fails this even without pipefail.
      statuses="$(dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n')" || return 1
      awk '$1 == "ii" { print $2 }' <<<"$statuses"
      ;;
    pacman) pacman -Qq ;;
    *) unknown_package_type "$1" ;;
  esac
}

# package_outdated_names TYPE: print installed packages of one type that have a newer version.
package_outdated_names() {
  case "$1" in
    brew) brew outdated --formula --quiet ;;
    cask) brew outdated --cask --quiet ;;
    apt) apt_upgradable_names ;;
    pacman) pacman_upgradable_names ;;
    *) unknown_package_type "$1" ;;
  esac
}

# package_detect_type NAME: print brew for a formula or cask for a cask.
# apt and pacman have one type each.
package_detect_type() {
  if [[ "$DOT_PACKAGE_MANAGER" == apt || "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    printf '%s\n' "$DOT_PACKAGE_MANAGER"
  elif brew info --json=v2 --formula "$1" >/dev/null 2>&1; then
    printf 'brew\n'
  elif brew info --json=v2 --cask "$1" >/dev/null 2>&1; then
    printf 'cask\n'
  else
    print_warning "Package '$1' is neither a formula nor a cask; assuming a formula"
    printf 'brew\n'
  fi
}

# package_refresh_index: download the newest package index. pacman downloads
# its package lists only as part of a full upgrade (pacman -Syu): new lists
# without the upgrade would make the next install a partial upgrade.
package_refresh_index() {
  case "$DOT_PACKAGE_MANAGER" in
    apt) apt_get update ;;
    pacman)
      print_info "pacman refreshes its package lists only with a full system upgrade (pacman -Syu)"
      pacman_as_root -Syu --noconfirm
      ;;
    *) brew update ;;
  esac
}

# package_upgrade_all: upgrade every outdated package, including packages
# that are not in a package list. apt-get upgrade never removes packages.
# pacman -Syu upgrades the whole system, as Arch requires.
package_upgrade_all() {
  local outdated

  if [[ "$DOT_PACKAGE_MANAGER" == apt ]]; then
    outdated="$(apt_upgradable_names)" || return 1
  elif [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    outdated="$(pacman_upgradable_names)" || return 1
  else
    outdated="$(brew outdated)" || return 1
  fi
  if [[ -z "$outdated" ]]; then
    print_success "All installed $(package_manager_label) packages are up to date"
    return 0
  fi
  print_info "Upgrading:"
  indent <<<"$outdated"
  if [[ "$DOT_PACKAGE_MANAGER" == apt ]]; then
    apt_get upgrade -y
  elif [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    pacman_as_root -Syu --noconfirm
  else
    brew_without_cleanup upgrade --yes
  fi
}

# install_package_list_batch FILE ENTRIES: install every entry in one command.
install_package_list_batch() {
  local list_file="$1" entries="$2" names

  if [[ "$(package_list_format "$list_file")" == brewfile ]]; then
    brew_without_cleanup bundle --file="$list_file"
    return
  fi
  names="$(cut -f 2 <<<"$entries")"
  # shellcheck disable=SC2086 # apt and pacman package names never contain spaces
  package_install "$(package_list_format "$list_file")" $names
}

# install_package_list FILE: install a package list in one batch. When the batch
# fails, retry one package at a time and record failures in DOT_FAILED_PACKAGES.
install_package_list() {
  local list_file="$1" list_label entries entry_type entry_name

  list_label="$(basename "$list_file")"
  require_package_list "$list_file" || return 1
  if ! entries="$(read_package_list "$list_file")"; then
    print_error "Failed to read package list: $(pretty_path "$list_file")"
    return 1
  fi
  [[ -n "$entries" ]] || return 0

  if install_package_list_batch "$list_file" "$entries"; then
    print_success "All packages in $list_label are installed"
    return 0
  fi

  # One bad name fails the whole batch, so retry one package at a time.
  # The list is on file descriptor 3: a package manager that reads stdin must
  # not swallow the rest of it.
  print_warning "Some packages in $list_label failed to install; trying them one at a time"
  while IFS=$'\t' read -r -u 3 entry_type entry_name; do
    print_info "Installing $entry_type package: $entry_name"
    if ! package_install "$entry_type" "$entry_name"; then
      print_warning "Failed to install $entry_type package: $entry_name"
      DOT_FAILED_PACKAGES+=("$entry_type:$entry_name")
    fi
  done 3<<<"$entries"
}

# load_package_names installed|outdated TYPE...: list the packages of each
# type into DOT_PACKAGE_NAMES__<kind>__<type>, once per run. Fails when a
# listing fails. Call it before a loop over package_is_installed or
# package_is_outdated, so a failed listing stops the command.
load_package_names() {
  local kind="$1" package_type names_var names
  shift

  for package_type in "$@"; do
    names_var="DOT_PACKAGE_NAMES__${kind}__$package_type"
    declare -p "$names_var" >/dev/null 2>&1 && continue
    if [[ "$kind" == installed ]]; then
      names="$(package_installed_names "$package_type")"
    else
      names="$(package_outdated_names "$package_type")"
    fi || {
      print_error "Failed to list $kind $package_type packages"
      return 1
    }
    printf -v "$names_var" '%s' "$names"
  done
}

# package_entry_types ENTRIES: print the package types in read_package_list
# output, one per line.
package_entry_types() {
  cut -f 1 <<<"$1" | sort -u
}

# package_listed_name TYPE NAME: brew list and brew outdated drop the tap from
# tap-qualified names (user/tap/name -> name). apt and pacman names have no slash.
package_listed_name() {
  printf '%s\n' "${2##*/}"
}

# package_name_in_list NAME LIST: LIST (newline-separated) contains the exact line NAME.
package_name_in_list() {
  grep -Fqx -- "$1" <<<"$2"
}

# package_is_installed TYPE NAME: the package is installed. After
# load_package_names this is a plain yes or no. Without it, the names load
# here and a failed listing returns 2.
package_is_installed() {
  local names_var="DOT_PACKAGE_NAMES__installed__$1"
  load_package_names installed "$1" || return 2
  package_name_in_list "$(package_listed_name "$1" "$2")" "${!names_var}"
}

# package_is_outdated TYPE NAME: the installed package has a newer version.
# The same rule as package_is_installed.
package_is_outdated() {
  local names_var="DOT_PACKAGE_NAMES__outdated__$1"
  load_package_names outdated "$1" || return 2
  package_name_in_list "$(package_listed_name "$1" "$2")" "${!names_var}"
}

# find_missing_packages FILE: print the entries of a package list that are not
# installed, as "<type><TAB><name>". Fails when a listing fails.
find_missing_packages() {
  local entries entry_type entry_name

  entries="$(read_package_list "$1")"
  [[ -n "$entries" ]] || return 0
  # shellcheck disable=SC2046 # one word per package type
  load_package_names installed $(package_entry_types "$entries") || return 1
  while IFS=$'\t' read -r entry_type entry_name; do
    package_is_installed "$entry_type" "$entry_name" || printf '%s\t%s\n' "$entry_type" "$entry_name"
  done <<<"$entries"
}

# save_failed_packages: publish a complete retry record without changing old records.
save_failed_packages() {
  local temp_file failed_file

  [[ "${#DOT_FAILED_PACKAGES[@]}" -gt 0 ]] || return 0
  print_warning "Failed to install ${#DOT_FAILED_PACKAGES[@]} package(s):"
  printf '  - %s\n' "${DOT_FAILED_PACKAGES[@]}"

  if ! mkdir -p "$FAILED_PACKAGES_DIR" || ! temp_file="$(mktemp "$FAILED_PACKAGES_DIR/.failed-XXXXXXXX")"; then
    print_error "Failed to create a failed package record in $(pretty_path "$FAILED_PACKAGES_DIR")"
    return 1
  fi

  # Retry only reads .txt files. Rename within the same directory after the write succeeds.
  failed_file="${temp_file##*/}"
  failed_file="$FAILED_PACKAGES_DIR/${failed_file#.}.txt"
  if ! (
    set -o pipefail
    printf '%s\n' "${DOT_FAILED_PACKAGES[@]}" | sort -u >"$temp_file"
  ) \
    || [[ -e "$failed_file" || -L "$failed_file" ]] || ! mv "$temp_file" "$failed_file"; then
    print_error "Failed to save failed package record: $(pretty_path "$failed_file")"
    rm -f "$temp_file"
    return 1
  fi
  print_info "Saved them to $(pretty_path "$failed_file"); retry with 'dot retry-failed'"
}
