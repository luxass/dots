# shellcheck shell=bash
# dot init: run every component's install step (dot/lib/components/).

cmd_init_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot init [--only LIST] [--skip LIST] [--dry-run]

Install everything this machine needs, one component at a time (list them with
'dot components'). Safe to run again: each step skips what is already
installed. A failed required component stops the run.

Then it offers the sign-ins and permissions that only you can do, one at a
time. Skip any of them; running init again offers what is left. With --yes or
without a terminal, it only lists them.

${BOLD}OPTIONS${RESET}
  --only LIST   Run only these components (comma-separated)
  --skip LIST   Skip these components (comma-separated)
  --dry-run     Print the plan and change nothing
EOF
}

cmd_init() {
  parse_component_options "$@" || return 1
  if [[ "${#DOT_UNPARSED_ARGS[@]}" -gt 0 ]]; then
    unknown_option init "${DOT_UNPARSED_ARGS[0]}"
    return 1
  fi

  if [[ "$DOT_DRY_RUN" == true ]]; then
    print_header "Setting up dotfiles (dry run: nothing changes)"
  else
    acquire_run_lock || return 1
    print_header "Setting up dotfiles"
  fi

  if ! run_component_phase install; then
    print_header "Setup stopped at a failed required component"
    return 1
  fi
  if [[ "$DOT_DRY_RUN" == true ]]; then
    print_header "Dry run complete (nothing changed)"
  else
    run_person_steps
    if [[ "${#PERSON_STEP_NAMES[@]}" -eq 0 ]]; then
      print_header "Setup complete"
    else
      print_header "Setup complete, except for the steps that need you"
    fi
  fi
}
