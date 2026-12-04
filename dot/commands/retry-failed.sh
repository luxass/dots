# shellcheck shell=bash
# dot retry-failed: retry packages that init recorded in FAILED_PACKAGES_DIR.

cmd_retry_failed_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot retry-failed

Retry every package a failed init recorded in $(pretty_path "$FAILED_PACKAGES_DIR")
(entries are <type>:<name>). See the package manager's error for each failed install.
Dot saves packages that still fail before it removes the old records.
EOF
}

cmd_retry_failed() {
  local failed_files=() record_dir record_paths="" failed_file entries entry package_type package_name
  local retry_count=0 success_count=0

  no_args "$@" || return 1
  print_header "Retrying failed package installations"

  # A missing queue is normal, but a blocked path is not.
  record_dir="$FAILED_PACKAGES_DIR"
  while [[ ! -e "$record_dir" && ! -L "$record_dir" ]]; do
    record_dir="$(dirname "$record_dir")" || return 1
  done
  if [[ ! -d "$record_dir" || ! -x "$record_dir" ]] \
    || { [[ "$record_dir" == "$FAILED_PACKAGES_DIR" ]] && ! record_paths="$(find "$record_dir/" -name '*.txt' -type f)"; }; then
    print_error "Failed to list failed package records: $(pretty_path "$FAILED_PACKAGES_DIR")"
    return 1
  fi
  if [[ -z "$record_paths" ]]; then
    print_info "No failed packages recorded"
    return 0
  fi
  while IFS= read -r failed_file; do
    failed_files+=("$failed_file")
  done <<<"$record_paths"

  if ! entries="$(sort -u "${failed_files[@]}")"; then
    print_error "Failed to read failed package records: $(pretty_path "$FAILED_PACKAGES_DIR")"
    return 1
  fi
  package_manager_require || return 1

  print_info "Found ${#failed_files[@]} failed package file(s)"
  DOT_FAILED_PACKAGES=()
  # The entries are on file descriptor 3, so an install that reads stdin cannot swallow them.
  while IFS= read -r -u 3 entry; do
    [[ -n "$entry" ]] || continue
    retry_count=$((retry_count + 1))
    package_type="${entry%%:*}"
    package_name="${entry#*:}"
    if [[ "$entry" != *:* || -z "$package_name" ]] || ! package_type_is_supported "$package_type"; then
      print_warning "Cannot retry '$entry'"
      DOT_FAILED_PACKAGES+=("$entry")
      continue
    fi
    print_info "Retrying $package_type package: $package_name"
    if package_install "$package_type" "$package_name"; then
      print_success "Installed $package_name"
      success_count=$((success_count + 1))
    else
      print_warning "Still failing: $package_name"
      DOT_FAILED_PACKAGES+=("$entry")
    fi
  done 3<<<"$entries"

  # Leave the old records in place until every remaining failure is saved.
  save_failed_packages || return 1
  if ! rm -f "${failed_files[@]}"; then
    print_error "Failed to remove old failed package records: $(pretty_path "$FAILED_PACKAGES_DIR")"
    return 1
  fi
  print_info "Retry complete: $success_count/$retry_count packages installed"
  if [[ "${#DOT_FAILED_PACKAGES[@]}" -eq 0 ]]; then
    print_success "All failed packages are now installed"
    return 0
  fi
  return 1
}
