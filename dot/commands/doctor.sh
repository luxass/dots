# shellcheck shell=bash
# dot doctor: run every component's check step and report problems. Read-only.

cmd_doctor_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot doctor [--only LIST] [--skip LIST] [--strict]

Check every component on this machine. Exits 1 when a required component's
check fails. Optional components only report, unless --strict is given.

${BOLD}OPTIONS${RESET}
  --only LIST   Check only these components (comma-separated)
  --skip LIST   Skip these components (comma-separated)
  --strict      Exit 1 when any check fails, optional components included
EOF
}

cmd_doctor() {
  local strict=false argument

  parse_component_options "$@" || return 1
  for argument in ${DOT_UNPARSED_ARGS[@]+"${DOT_UNPARSED_ARGS[@]}"}; do
    if [[ "$argument" != --strict ]]; then
      unknown_option doctor "$argument"
      return 1
    fi
    strict=true
  done
  # doctor never changes anything, so --dry-run is the same as a normal run.
  DOT_DRY_RUN=false

  print_header "Running diagnostics"
  # dot adds ~/.local/bin for itself; ask about the PATH it started with.
  if (PATH="$DOT_CALLER_PATH" && hash -r && command -v dot >/dev/null 2>&1); then
    print_success "dot is on PATH"
  else
    print_warning "dot is not on PATH; run '$DOT_ROOT/bin/dot link'"
  fi

  if ! run_component_phase check; then
    print_header "Critical checks failed (required components marked ✗ above)"
    return 1
  fi
  if [[ "$strict" == true ]] && component_results_include failed; then
    print_header "Checks failed (--strict counts the optional components marked ✗ above)"
    return 1
  fi
  print_header "All critical checks passed"
}
