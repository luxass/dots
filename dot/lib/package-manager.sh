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

# shellcheck source=../platforms/linux/apt/packages.sh
source "$DOT_ROOT/platforms/linux/apt/packages.sh"
# shellcheck source=../platforms/linux/pacman/packages.sh
source "$DOT_ROOT/platforms/linux/pacman/packages.sh"
# shellcheck source=../platforms/macos/packages.sh
source "$DOT_ROOT/platforms/macos/packages.sh"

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

# package_native TYPE ACTION [ARGS...]: route explicit verbs to native tools.
package_native() {
  local package_type="$1"
  shift
  case "$package_type" in
    brew | cask) brew_package "$package_type" "$@" ;;
    apt) apt_package "$@" ;;
    pacman) pacman_package "$@" ;;
    *) unknown_package_type "$package_type" ;;
  esac
}

package_install() {
  local package_type="$1"
  shift
  package_native "$package_type" install "$@"
}

package_upgrade() {
  local package_type="$1"
  shift
  package_native "$package_type" upgrade "$@"
}

package_uninstall() {
  local package_type="$1"
  shift
  package_native "$package_type" uninstall "$@"
}

package_installed_names() { package_native "$1" installed; }
package_outdated_names() { package_native "$1" outdated; }

package_detect_type() {
  case "$DOT_PACKAGE_MANAGER" in
    apt | pacman) printf '%s\n' "$DOT_PACKAGE_MANAGER" ;;
    brew) brew_detect_type "$1" ;;
    *) package_manager_require ;;
  esac
}

package_refresh_index() { package_native "$DOT_PACKAGE_MANAGER" refresh; }

# A pacman refresh is itself an upgrade. Only refresh during init if
# there is something missing. For updates, checkupdates uses a private index.
package_install_base() {
  local base_list="$1" missing
  if [[ "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    require_package_list "$base_list" || return 1
    missing="$(find_missing_packages "$base_list")" || return 1
    if [[ -z "$missing" ]]; then
      print_success "All packages in $(basename "$base_list") are installed"
      return 0
    fi
  fi
  if [[ "$DOT_PACKAGE_MANAGER" != brew ]]; then
    package_refresh_or_fail || return 1
  fi
  install_package_list "$base_list"
}

package_refresh_or_fail() {
  print_info "Updating the $(package_manager_label) package index"
  package_refresh_index || {
    print_error "Failed to update the $(package_manager_label) package index"
    return 1
  }
}

# Both dot update and dot package update use the same transaction policy.
package_update_lists() {
  local list_argument="$1" list_names="${2:-}" list_name list_file
  local entries types entry_type entry_name updated=() failed=() pacman_targets=()

  if [[ "$DOT_PACKAGE_MANAGER" != pacman ]]; then
    package_refresh_or_fail || return 1
  fi
  if [[ "$list_argument" == all ]]; then
    package_upgrade_all || {
      print_error "Failed to upgrade $(package_manager_label) packages"
      return 1
    }
    return 0
  fi

  for list_name in $list_names; do
    list_file="$(package_list_file "$list_name")" || return 1
    if [[ "$list_name" == work ]]; then
      validate_work_brewfile "$list_file" || return 1
    fi
    entries="$(read_package_list "$list_file")"
    [[ -n "$entries" ]] || continue
    types="$(package_entry_types "$entries")"
    # shellcheck disable=SC2086 # one word per package type
    load_package_names installed $types || return 1
    # shellcheck disable=SC2086
    load_package_names outdated $types || return 1

    # The list is on file descriptor 3, so an upgrade that reads stdin cannot swallow it.
    while IFS=$'\t' read -r -u 3 entry_type entry_name; do
      if ! package_is_installed "$entry_type" "$entry_name"; then
        print_warning "$entry_type package $entry_name is not installed; skipping"
        continue
      fi
      package_is_outdated "$entry_type" "$entry_name" || continue

      if [[ "$entry_type" == pacman ]]; then
        pacman_targets+=("$entry_name")
        continue
      fi
      print_info "Upgrading $entry_type package: $entry_name"
      if package_upgrade "$entry_type" "$entry_name"; then
        updated+=("$entry_name ($entry_type)")
      else
        failed+=("$entry_name ($entry_type)")
      fi
    done 3<<<"$entries"
  done

  if [[ "${#pacman_targets[@]}" -gt 0 ]]; then
    package_upgrade pacman "${pacman_targets[@]}" || return 1
    updated=("${pacman_targets[@]}")
  fi

  if [[ "${#updated[@]}" -gt 0 ]]; then
    print_success "Upgraded ${#updated[@]} package(s):"
    printf '  - %s\n' "${updated[@]}"
  elif [[ "${#failed[@]}" -eq 0 ]]; then
    print_success "Every package in the $list_argument list is up to date"
  fi
  if [[ "${#failed[@]}" -gt 0 ]]; then
    print_error "Failed to upgrade ${#failed[@]} package(s):"
    printf '  - %s\n' "${failed[@]}" >&2
    return 1
  fi
}

# Include outdated packages outside the managed lists.
package_upgrade_all() {
  local outdated
  outdated="$(package_native "$DOT_PACKAGE_MANAGER" outdated-all)" || return 1
  if [[ -z "$outdated" ]]; then
    print_success "All installed $(package_manager_label) packages are up to date"
    return 0
  fi
  print_info "Upgrading:"
  indent <<<"$outdated"
  package_native "$DOT_PACKAGE_MANAGER" upgrade-all
}

# install_package_list_batch FILE ENTRIES: install every entry in one command.
install_package_list_batch() {
  local list_file="$1" entries="$2" names

  if [[ "$(package_list_format "$list_file")" == brewfile ]]; then
    package_native brew bundle "$list_file"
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
