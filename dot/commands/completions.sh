# shellcheck shell=bash
# dot completions: print Fish command candidates from the same list as dot help.

cmd_completions_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot completions

Print one command name and description per line, separated by a tab.
Fish reads this list when completing dot commands.
EOF
}

cmd_completions() {
  local summary
  no_args "$@" || return 1
  for summary in "${DOT_COMMAND_SUMMARIES[@]}"; do
    printf '%s\t%s\n' "${summary%%|*}" "${summary#*|}"
  done
}
