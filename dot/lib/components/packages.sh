# shellcheck shell=bash
# Packages from the package lists (package-lists.sh): packages/bundle, and
# packages/bundle.work when you confirm, on macOS; packages/apt on Debian and Ubuntu;
# packages/pacman on Arch Linux.
define_component packages required "System packages (Homebrew, apt, or pacman)"

component_packages_install() {
  local base_list work_list

  package_manager_require || return 1
  DOT_FAILED_PACKAGES=()

  # apt installs from the local index, which a fresh machine may not have yet.
  # pacman refreshes its index only with a full upgrade, so its later installs
  # never make a partial upgrade.
  if [[ "$DOT_PACKAGE_MANAGER" == apt || "$DOT_PACKAGE_MANAGER" == pacman ]]; then
    print_info "Updating the $(package_manager_label) package index"
    package_refresh_index || {
      print_error "Failed to update the $(package_manager_label) package index"
      return 1
    }
  fi

  base_list="$(package_list_file base)" || return 1
  install_package_list "$base_list" || return 1

  if [[ "$DOT_PACKAGE_MANAGER" == brew ]]; then
    work_list="$(package_list_file work)" || return 1
    if [[ -f "$work_list" ]] && confirm "Install work packages ($(pretty_path "$work_list"))?" n; then
      validate_work_brewfile "$work_list" || return 1
      install_package_list "$work_list" || return 1
    fi
  fi

  save_failed_packages || return 1
}

# Refresh the index, then upgrade every outdated package.
component_packages_update() {
  local label

  package_manager_require || return 1
  label="$(package_manager_label)"
  print_info "Updating the $label package index"
  if ! package_refresh_index; then
    print_error "Failed to update the $label package index"
    return 1
  fi
  if ! package_upgrade_all; then
    print_error "Failed to upgrade $label packages"
    return 1
  fi
  print_success "Installed $label packages are up to date"
  print_info "Run 'dot init --only packages' to install new package list entries."
}

component_packages_check() {
  local list_name list_file missing

  package_manager_require || return 1
  for list_name in $(package_list_names); do
    list_file="$(package_list_file "$list_name")" || return 1
    require_package_list "$list_file" || return 1
    missing="$(find_missing_packages "$list_file")" || return 1
    if [[ -z "$missing" ]]; then
      print_success "Every package in $(basename "$list_file") is installed"
    else
      print_warning "Missing packages in $(basename "$list_file"):"
      tr '\t' ' ' <<<"$missing" | indent >&2
      print_info "Run 'dot init --only packages' to install missing packages. 'dot update' only upgrades installed packages."
    fi
  done
}
