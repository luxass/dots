# shellcheck shell=bash
# Package lists: what this machine should have installed.
#   packages/bundle       macOS base (Brewfile): every Mac
#   packages/bundle.work  macOS work (Brewfile, formulas only); init asks first
#   packages/apt          Debian and Ubuntu base: one apt package per line
# Entries are read as "<type><TAB><name>", where type is brew, cask, or apt.
# Installing them is package-manager.sh's job.

# package_list_file base|work: print the package list for a list name on this
# platform (DOT_PACKAGE_MANAGER).
package_list_file() {
  case "$DOT_PACKAGE_MANAGER:$1" in
    brew:base) printf '%s\n' "$PACKAGES_DIR/bundle" ;;
    brew:work) printf '%s\n' "$PACKAGES_DIR/bundle.work" ;;
    apt:base) printf '%s\n' "$PACKAGES_DIR/apt" ;;
    apt:work)
      print_error "The work package list is macOS only (packages/bundle.work)"
      return 1
      ;;
    :base | :work)
      print_error "No supported package manager on $(platform_label): dot supports Homebrew on macOS and apt on Debian and Ubuntu"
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

# package_list_format FILE: print brewfile for packages/bundle*, else apt.
package_list_format() {
  case "${1##*/}" in
    bundle*) printf 'brewfile\n' ;;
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

# parse_apt_entry LINE: print "apt<TAB><name>" for a line of packages/apt.
# A # starts a comment. Fails for comments, blank lines, and invalid names.
parse_apt_entry() {
  local line="${1%%#*}"

  line="${line//[[:space:]]/}"
  [[ -n "$line" ]] || return 1
  if [[ ! "$line" =~ ^[a-z0-9][a-z0-9+.-]+$ ]]; then
    print_warning "Ignoring invalid apt package name: $line"
    return 1
  fi
  printf 'apt\t%s\n' "$line"
}

# parse_package_list_entry brewfile|apt LINE: parse one line of a list.
parse_package_list_entry() {
  if [[ "$1" == brewfile ]]; then
    parse_brewfile_entry "$2"
  else
    parse_apt_entry "$2"
  fi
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
package_list_entry_type() {
  local list_file="$1" package_name="$2" entry_type entry_name

  while IFS=$'\t' read -r entry_type entry_name; do
    if [[ "$entry_name" == "$package_name" ]]; then
      printf '%s\n' "$entry_type"
      return 0
    fi
  done < <(read_package_list "$list_file")
  return 1
}

# package_list_add FILE TYPE NAME: add a package to a list in sorted order.
# In a Brewfile, formulas stay before casks. Comments and taps stay where they are.
package_list_add() {
  local list_file="$1" package_type="$2" package_name="$3"
  local format package_line inserted=false temp_file line parsed existing_type existing_name

  format="$(package_list_format "$list_file")"
  case "$format:$package_type" in
    brewfile:brew | brewfile:cask) package_line="$package_type \"$package_name\"" ;;
    apt:apt) package_line="$package_name" ;;
    *)
      print_error "Cannot add a $package_type package to $(basename "$list_file")"
      return 1
      ;;
  esac

  mkdir -p "$(dirname "$list_file")" || return 1
  [[ -f "$list_file" ]] || touch "$list_file" || return 1
  temp_file="$(mktemp "$list_file.XXXXXX")" || return 1

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$inserted" == false ]] && parsed="$(parse_package_list_entry "$format" "$line" 2>/dev/null)"; then
      IFS=$'\t' read -r existing_type existing_name <<<"$parsed"
      if [[ "$existing_type" == "$package_type" && "$package_name" < "$existing_name" ]] \
        || [[ "$package_type" == brew && "$existing_type" == cask ]]; then
        printf '%s\n' "$package_line" >>"$temp_file"
        inserted=true
      fi
    fi
    printf '%s\n' "$line" >>"$temp_file"
  done <"$list_file"
  if [[ "$inserted" == false ]]; then
    printf '%s\n' "$package_line" >>"$temp_file"
  fi
  mv "$temp_file" "$list_file"
}

# package_list_remove FILE NAME: remove a package from a list and print the
# removed entry's type. Fails when the package is not in the file.
package_list_remove() {
  local list_file="$1" package_name="$2" removed_type temp_file line parsed entry_type entry_name format

  removed_type="$(package_list_entry_type "$list_file" "$package_name")" || return 1
  format="$(package_list_format "$list_file")"
  temp_file="$(mktemp "$list_file.XXXXXX")" || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    if parsed="$(parse_package_list_entry "$format" "$line" 2>/dev/null)"; then
      IFS=$'\t' read -r entry_type entry_name <<<"$parsed"
      [[ "$entry_name" == "$package_name" ]] && continue
    fi
    printf '%s\n' "$line" >>"$temp_file"
  done <"$list_file"
  mv "$temp_file" "$list_file" || return 1
  printf '%s\n' "$removed_type"
}

# validate_work_brewfile FILE: the work Brewfile takes formulas only. Casks
# belong in packages/bundle.
validate_work_brewfile() {
  local entry_type entry_name

  while IFS=$'\t' read -r entry_type entry_name; do
    if [[ "$entry_type" == cask ]]; then
      print_error "Work Brewfile contains cask '$entry_name'; casks belong in packages/bundle"
      return 1
    fi
  done < <(read_package_list "$1")
}
