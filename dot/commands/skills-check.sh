# shellcheck shell=bash
# dot skills-check: how long ago each shared skill was updated. The report is a
# Blood program, tools/skill-lock-report, built on first use and when it changes.

readonly SKILL_LOCK_REPORT_SOURCE="$DOTFILES_DIR/tools/skill-lock-report"
readonly SKILL_LOCK_REPORT_BIN="${XDG_CACHE_HOME:-$HOME/.cache}/dot/skill-lock-report"

cmd_skills_check_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot skills-check [--max-age DAYS] [--stale] [--check]

List how long ago each skill in the shared skills lock was updated, oldest
first, and mark old ones as stale. It does not check upstream for new versions.
Needs Blood and Clang to build the report on first use and when it changes.

${BOLD}OPTIONS${RESET}
  --max-age DAYS  Age at which a skill is stale (default 90)
  --stale         List only stale skills
  --check         Exit 1 when a skill is stale

Exits 2 when the report cannot be made.
EOF
}

# skill_lock_report_is_current: the built report exists and no source is newer.
skill_lock_report_is_current() {
  local source

  [[ -x "$SKILL_LOCK_REPORT_BIN" ]] || return 1
  for source in "$SKILL_LOCK_REPORT_SOURCE"/*.blood; do
    [[ ! "$source" -nt "$SKILL_LOCK_REPORT_BIN" ]] || return 1
  done
}

# skill_lock_report_build: build beside the old binary, then replace it, so a
# failed build leaves the old one.
skill_lock_report_build() {
  local blood=blood new="$SKILL_LOCK_REPORT_BIN.new.$$"

  # Linux installs Blood in ~/.blood, which only Fish adds to PATH.
  if ! command_exists blood; then
    blood="$BLOOD_BIN"
    if [[ ! -x "$blood" ]]; then
      print_error "dot skills-check needs Blood; run 'dot init --only packages,blood'"
      return 1
    fi
  fi

  print_info "Building the skill lock report" >&2
  mkdir -p "$(dirname "$SKILL_LOCK_REPORT_BIN")" || return 1
  # blood finds package.blood from the current directory.
  if ! (cd "$SKILL_LOCK_REPORT_SOURCE" && "$blood" build skill_lock_report.main -o "$new") </dev/null >&2 \
    || ! mv -f "$new" "$SKILL_LOCK_REPORT_BIN"; then
    rm -f "$new"
    print_error "Failed to build the skill lock report"
    return 1
  fi
}

cmd_skills_check() {
  skill_lock_report_is_current || skill_lock_report_build || return 2
  "$SKILL_LOCK_REPORT_BIN" "$@" "$SKILLS_LOCK"
}
