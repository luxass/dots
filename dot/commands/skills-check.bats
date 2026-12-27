#!/usr/bin/env bats
# dot skills-check: blood is a stub that "builds" a script which prints its
# arguments and exits with $report_status. The report's own tests are in Blood.
# shellcheck disable=SC2329 # skills-check calls the command stubs

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  blood_log="$DOT_TEST_TMP/blood-args"
  blood_status=0
  report_status=0
  export blood_log blood_status report_status
}

teardown() {
  cleanup_dot_test
}

stub_blood() {
  blood() {
    printf '%s\n' "$PWD $1 $2 $3" >>"$blood_log"
    [[ "$blood_status" == 0 ]] || return "$blood_status"
    # shellcheck disable=SC2016 # the built script expands these
    printf '#!/bin/bash\necho "report: $*"\nexit "$report_status"\n' >"$4"
    chmod +x "$4"
  }
}

@test "skills-check builds the report once, then passes its options and the tracked lock" {
  stub_blood
  run cmd_skills_check --stale --max-age 30
  [ "$status" -eq 0 ]
  output_has "Building" "report: --stale --max-age 30 $DOTFILES_DIR/shared/agents/.skill-lock.json"
  run cmd_skills_check
  [ "$status" -eq 0 ]
  output_lacks "Building"
  [ "$(cat "$blood_log")" = "$DOTFILES_DIR/tools/skill-lock-report build skill_lock_report.main -o" ]
}

@test "skills-check rebuilds when a source is newer than the report" {
  stub_blood
  cmd_skills_check
  touch -t 200001010000 "$SKILL_LOCK_REPORT_BIN"
  cmd_skills_check
  [ "$(grep -c . "$blood_log")" -eq 2 ]
}

@test "skills-check returns the report's exit status" {
  stub_blood
  report_status=1
  run cmd_skills_check --check
  [ "$status" -eq 1 ]
}

@test "skills-check keeps the old report and exits 2 when the build fails" {
  stub_blood
  cmd_skills_check
  touch -t 200001010000 "$SKILL_LOCK_REPORT_BIN"
  blood_status=1
  run cmd_skills_check
  [ "$status" -eq 2 ]
  output_has "Failed to build"
  output_lacks "report:"
  [ -x "$SKILL_LOCK_REPORT_BIN" ]
  [ "$(find "$(dirname "$SKILL_LOCK_REPORT_BIN")" -type f | grep -c .)" -eq 1 ]
}

@test "skills-check says how to install Blood when it is missing" {
  PATH=/usr/bin:/bin
  run cmd_skills_check
  [ "$status" -eq 2 ]
  output_has "dot init --only packages,blood"
}
