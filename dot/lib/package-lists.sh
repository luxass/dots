# shellcheck shell=bash
# Package lists: what this machine should have installed.
#   packages/bundle       macOS base (Brewfile): every Mac
#   packages/bundle.work  macOS work (Brewfile, formulas only); init asks first
#   packages/apt          Debian and Ubuntu base: one apt package per line
#   packages/pacman       Arch Linux base: one pacman package per line
# Entries are read as "<type><TAB><name>", where type is brew, cask, apt, or pacman.
# Installing them is package-manager.sh's job.

# package_list_file base|work: print the package list for a list name on this
# platform (DOT_PACKAGE_MANAGER).
package_list_file() {
  case "$DOT_PACKAGE_MANAGER:$1" in
    brew:base) printf '%s\n' "$PACKAGES_DIR/bundle" ;;
    brew:work) printf '%s\n' "$PACKAGES_DIR/bundle.work" ;;
    apt:base) printf '%s\n' "$PACKAGES_DIR/apt" ;;
    pacman:base) printf '%s\n' "$PACKAGES_DIR/pacman" ;;
    apt:work | pacman:work)
      print_error "The work package list is macOS only (packages/bundle.work)"
      return 1
      ;;
    :base | :work)
      print_error "No supported package manager on $(platform_label): dot supports Homebrew on macOS, apt on Debian and Ubuntu, and pacman on Arch Linux"
      return 1
      ;;
    *)
      print_error "Unknown package list '$1': expected base or work"
      return 1
      ;;
  esac
}

# package_list_names: print the package lists, base first, then work on macOS
# when packages/bundle.work exists.
package_list_names() {
  printf 'base\n'
  if [[ "$DOT_PACKAGE_MANAGER" == brew && -f "$PACKAGES_DIR/bundle.work" ]]; then
    printf 'work\n'
  fi
}

# require_package_list FILE: the list file exists. A missing list is an error,
# never an empty list: every platform has a base list.
require_package_list() {
  [[ -f "$1" ]] && return 0
  print_error "Package list not found: $(pretty_path "$1")"
  return 1
}

# package_list_format FILE: print brewfile for packages/bundle*, pacman for
# packages/pacman, else apt. The apt and pacman formats hold one name per line.
package_list_format() {
  case "${1##*/}" in
    bundle*) printf 'brewfile\n' ;;
    pacman) printf 'pacman\n' ;;
    *) printf 'apt\n' ;;
  esac
}

# parse_brewfile_entry LINE: print "<brew|cask><TAB><name>". Fails for other
# lines, such as comments, blank lines, and taps.
parse_brewfile_entry() {
  local line="$1"

  [[ "$line" =~ ^[[:space:]]*# ]] && return 1
  [[ -z "${line//[[:space:]]/}" ]] && return 1
  if [[ "$line" =~ ^[[:space:]]*brew[[:space:]]+\"([^\"]+)\" ]]; then
    printf 'brew\t%s\n' "${BASH_REMATCH[1]}"
    return 0
  fi
  if [[ "$line" =~ ^[[:space:]]*cask[[:space:]]+\"([^\"]+)\" ]]; then
    printf 'cask\t%s\n' "${BASH_REMATCH[1]}"
    return 0
  fi
  return 1
}

# parse_name_per_line_entry TYPE PATTERN LINE: print "TYPE<TAB><name>" for a
# line of a one-name-per-line list. A # starts a comment. Fails for comments,
# blank lines, and names that do not match PATTERN.
parse_name_per_line_entry() {
  local package_type="$1" pattern="$2" line="${3%%#*}"

  line="${line//[[:space:]]/}"
  [[ -n "$line" ]] || return 1
  if [[ ! "$line" =~ $pattern ]]; then
    print_warning "Ignoring invalid $package_type package name: $line"
    return 1
  fi
  printf '%s\t%s\n' "$package_type" "$line"
}

# parse_apt_entry LINE: print "apt<TAB><name>" for a line of packages/apt.
parse_apt_entry() {
  parse_name_per_line_entry apt '^[a-z0-9][a-z0-9+.-]+$' "$1"
}

# parse_pacman_entry LINE: print "pacman<TAB><name>" for a line of
# packages/pacman. Arch names are lowercase letters, digits, and @._+-, and
# never start with a hyphen or a dot.
parse_pacman_entry() {
  parse_name_per_line_entry pacman '^[a-z0-9@_+][a-z0-9@._+-]*$' "$1"
}

# parse_package_list_entry brewfile|apt|pacman LINE: parse one line of a list.
parse_package_list_entry() {
  case "$1" in
    brewfile) parse_brewfile_entry "$2" ;;
    pacman) parse_pacman_entry "$2" ;;
    *) parse_apt_entry "$2" ;;
  esac
}

# read_package_list FILE: print every entry of a package list as "<type><TAB><name>".
read_package_list() {
  local list_file="$1" line parsed format

  [[ -f "$list_file" ]] || return 0
  format="$(package_list_format "$list_file")"
  while IFS= read -r line || [[ -n "$line" ]]; do
    parsed="$(parse_package_list_entry "$format" "$line")" || continue
    printf '%s\n' "$parsed"
  done <"$list_file"
}

# package_list_entry_type FILE NAME: print the type of a package in a list, or fail.
# The entries are read whole first: returning early from a pipe would leave
# read_package_list writing to a closed one.
package_list_entry_type() {
  local package_name="$2" entries entry_type entry_name

  entries="$(read_package_list "$1")"
  while IFS=$'\t' read -r entry_type entry_name; do
    if [[ "$entry_name" == "$package_name" ]]; then
      printf '%s\n' "$entry_type"
      return 0
    fi
  done <<<"$entries"
  return 1
}

# package_list_line FILE TYPE NAME: print the line that lists a package in
# FILE's format, or fail when FILE cannot hold that package type.
package_list_line() {
  case "$(package_list_format "$1"):$2" in
    brewfile:brew | brewfile:cask) printf '%s "%s"\n' "$2" "$3" ;;
    apt:apt | pacman:pacman) printf '%s\n' "$3" ;;
    *)
      print_error "Cannot add a $2 package to $(basename "$1")"
      return 1
      ;;
  esac
}

# print_package_list_with FILE TYPE NAME: print FILE with a package added in
# sorted order. In a Brewfile, formulas stay before casks. Comments and taps
# stay where they are. Fails on the first failed write.
print_package_list_with() {
  local list_file="$1" package_type="$2" package_name="$3"
  local format package_line inserted=false line parsed existing_type existing_name
  # Byte order, so every Bash version and locale sorts names the same way.
  local LC_ALL=C

  format="$(package_list_format "$list_file")"
  package_line="$(package_list_line "$list_file" "$package_type" "$package_name")" || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$inserted" == false ]] && parsed="$(parse_package_list_entry "$format" "$line" 2>/dev/null)"; then
      IFS=$'\t' read -r existing_type existing_name <<<"$parsed"
      if [[ "$existing_type" == "$package_type" && "$package_name" < "$existing_name" ]] \
        || [[ "$package_type" == brew && "$existing_type" == cask ]]; then
        printf '%s\n' "$package_line" || return 1
        inserted=true
      fi
    fi
    printf '%s\n' "$line" || return 1
  done <"$list_file"
  if [[ "$inserted" == false ]]; then
    printf '%s\n' "$package_line" || return 1
  fi
}

# print_package_list_without FILE NAME: print FILE without the lines that list
# a package. Fails on the first failed write.
print_package_list_without() {
  local list_file="$1" package_name="$2" format line parsed

  format="$(package_list_format "$list_file")"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if parsed="$(parse_package_list_entry "$format" "$line" 2>/dev/null)" \
      && [[ "${parsed#*$'\t'}" == "$package_name" ]]; then
      continue
    fi
    printf '%s\n' "$line" || return 1
  done <"$list_file"
}

# package_list_add FILE TYPE NAME: add a package to a list. On any failure the
# list is unchanged.
package_list_add() {
  local list_file="$1"

  package_list_line "$@" >/dev/null || return 1
  mkdir -p "$(dirname "$list_file")" || return 1
  [[ -f "$list_file" ]] || touch "$list_file" || return 1
  write_file_atomically "$list_file" print_package_list_with "$@"
}

# package_list_remove FILE NAME: remove a package from a list. Fails when the
# package is not in the file. On any failure the list is unchanged.
package_list_remove() {
  package_list_entry_type "$1" "$2" >/dev/null || return 1
  write_file_atomically "$1" print_package_list_without "$1" "$2"
}

# validate_work_brewfile FILE: the work Brewfile takes formulas only. Casks
# belong in packages/bundle.
validate_work_brewfile() {
  local entries entry_type entry_name

  entries="$(read_package_list "$1")"
  while IFS=$'\t' read -r entry_type entry_name; do
    if [[ "$entry_type" == cask ]]; then
      print_error "Work Brewfile contains cask '$entry_name'; casks belong in packages/bundle"
      return 1
    fi
  done <<<"$entries"
}
