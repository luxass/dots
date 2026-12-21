# shellcheck shell=bash
# dot lint: shellcheck, shfmt, and the bats tests, at the versions pinned in
# .mise.toml, then a Fish syntax check and the Pi extension checks.

cmd_lint_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot lint

Run shellcheck and shfmt over dot's shell code, then every *.bats test under
dot/ on the system Bash (/bin/bash: Bash 3.2 on macOS), several files at a
time. A passing test file prints one line; a failing one prints its full
report. Then parse the tracked Fish files when Fish is installed, and run the
Pi extension tests (stow/pi/.pi/agent/extensions/*/test/) when Node can run
TypeScript. Style comes from .shellcheckrc and .editorconfig. The pre-push
hook and CI run this.
EOF
}

# lint_tool TOOL ARGS...: run a tool at the version pinned in .mise.toml.
# mise only puts those tools on PATH inside the repository in an activated
# shell, so run them through `mise exec` from the repository. That also covers
# Git hooks, GUI clients, and running dot from another directory.
lint_tool() {
  (cd "$DOTFILES_DIR" && mise exec -- "$@")
}

# lint_bats TEST_FILE...: run the bats test files on the system Bash, several
# files at a time. bats, the tests, and every dot they start find bash through
# PATH, so /bin goes first: /bin/bash is Bash 3.2 on macOS, the oldest version
# dot supports, even when a newer Homebrew Bash comes earlier on PATH.
# Each file runs in its own bats process (lint_bats_file). Test files share
# nothing: every test works in its own temporary HOME.
lint_bats() {
  local jobs

  jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null)" || jobs=2
  (
    cd "$DOTFILES_DIR" || exit 1
    export PATH="/bin:$PATH"
    # Each xargs job is a new bash that loads dot for lint_bats_file. Paths
    # relative to the repository keep the report lines short.
    # shellcheck disable=SC2016 # the new bash expands $1 and $2
    printf '%s\0' "${@#"$DOTFILES_DIR"/}" \
      | xargs -0 -n 1 -P "$jobs" /bin/bash -c 'source "$1" && lint_bats_file "$2"' _ "$DOT_ROOT/bin/dot"
  )
}

# lint_bats_file TEST_FILE: run one test file and print its report in one
# piece, so reports from files that run at the same time do not mix. A passing
# file is one line, plus its skipped tests. A failing file prints bats' full report.
lint_bats_file() {
  local report status=0 skipped

  report="$(mise exec -- bats "$1" 2>&1)" || status=$?
  if [[ "$status" -ne 0 ]]; then
    printf 'not ok %s\n%s\n' "$1" "$report"
    return 1
  fi
  skipped="$(grep -E '^ok [0-9]+ .* # skip' <<<"$report" || true)"
  printf 'ok %s (%s tests)%s\n' "$1" "$(grep -c '^ok ' <<<"$report")" "${skipped:+$'\n'$skipped}"
}

# lint_mise_trusts_repo: succeed when mise trusts the repository's .mise.toml.
# The output is captured before matching: `mise ... | grep -q` fails under
# pipefail when grep stops reading early and mise is still writing.
lint_mise_trusts_repo() {
  local trust
  trust="$(cd "$DOTFILES_DIR" && mise trust --show 2>/dev/null)" || return 1
  [[ $'\n'"$trust"$'\n' == *': trusted'$'\n'* ]]
}

cmd_lint() {
  local files tests

  no_args "$@" || return 1
  command_exists mise || {
    print_error "mise is missing; install it with 'dot init --only packages' (macOS) or 'dot init --only linux_extras' (Linux)"
    return 1
  }
  if ! lint_mise_trusts_repo; then
    print_error "mise does not trust $(pretty_path "$DOTFILES_DIR/.mise.toml"); run 'mise trust' in $(pretty_path "$DOTFILES_DIR")"
    return 1
  fi

  files=(
    "$DOT_ROOT/bin/dot"
    "$DOT_ROOT"/lib/*.sh
    "$DOT_ROOT"/lib/components/*.sh
    "$DOT_ROOT"/platforms/macos/*.sh
    "$DOT_ROOT"/platforms/linux/*.sh
    "$DOT_ROOT"/platforms/linux/*/*.sh
    "$DOT_ROOT"/commands/*.sh
    "$DOT_ROOT"/tests/*.bash
    "$DOT_ROOT"/tests/headless-ubuntu
    "$DOT_ROOT"/tests/headless-arch
    "$DOTFILES_DIR"/.githooks/*
  )
  tests=("$DOT_ROOT"/lib/*.bats "$DOT_ROOT"/lib/components/*.bats "$DOT_ROOT"/commands/*.bats "$DOT_ROOT"/tests/*.bats "$DOT_ROOT"/platforms/macos/*.bats "$DOT_ROOT"/platforms/linux/*/*.bats)

  lint_tool shellcheck "${files[@]}" "${tests[@]}" || return 1
  lint_tool shfmt --diff "${files[@]}" "${tests[@]}" || {
    print_error "Formatting differs; run: mise exec -- shfmt --write dot .githooks"
    return 1
  }
  lint_bats "${tests[@]}" || {
    print_error "bats tests failed"
    return 1
  }
  print_success "Shell code is clean and tests pass on Bash $(/bin/bash -c 'printf %s "$BASH_VERSION"')"
  lint_fish_syntax || return 1
  lint_pi_extensions || return 1
  lint_pi_packages
}

# lint_fish_syntax [FISH_DIR]: parse every Fish file of a configuration
# directory (default: the tracked one) without running it. The bats tests cover
# behavior; this catches a syntax error in a file no test loads. Without Fish
# this warns and skips.
lint_fish_syntax() {
  local fish_dir="${1:-$STOW_DIR/fish/.config/fish}" file count=0 failed=0

  if ! command_exists fish; then
    print_warning "Skipping the Fish syntax check: Fish is not installed"
    return 0
  fi
  for file in "$fish_dir"/config.fish "$fish_dir"/conf.d/*.fish "$fish_dir"/functions/*.fish "$fish_dir"/completions/*.fish; do
    [[ -f "$file" ]] || continue
    count=$((count + 1))
    if ! fish --no-execute "$file"; then
      print_error "Fish syntax error in $(pretty_path "$file")"
      failed=1
    fi
  done
  [[ "$failed" -eq 0 ]] || return 1
  print_success "Fish files parse ($count files)"
}

# lint_pi_extensions: run the Pi extension tests with Node's built-in test
# runner. They need a Node that strips TypeScript types (22.18 or newer), so
# without one this warns and skips instead of failing. Extensions with their
# own package.json are left out here; lint_pi_packages checks them.
lint_pi_extensions() {
  local test_file pi_tests=() output

  for test_file in "$DOTFILES_DIR"/stow/pi/.pi/agent/extensions/*/test/*.test.ts; do
    [[ -e "$test_file" ]] || continue
    [[ -f "${test_file%/test/*}/package.json" ]] && continue
    pi_tests+=("$test_file")
  done
  [[ "${#pi_tests[@]}" -gt 0 ]] || return 0
  if ! command_exists node || ! node -e 'process.exit(process.features.typescript ? 0 : 1)' 2>/dev/null; then
    print_warning "Skipping Pi extension tests: they need Node 22.18 or newer"
    return 0
  fi
  if ! output="$(cd "$DOTFILES_DIR" && NODE_NO_WARNINGS=1 node --test "${pi_tests[@]}" 2>&1)"; then
    printf '%s\n' "$output" >&2
    print_error "Pi extension tests failed"
    return 1
  fi
  print_success "Pi extension tests pass ($(grep -E '^ℹ tests ' <<<"$output" | awk '{ print $3 }') tests)"
}

# lint_pi_packages: type-check and test the Pi workspace packages (extensions
# with their own package.json) through the workspace's `check` script. pnpm
# checks the lockfile against the release-age policy before running scripts, so
# this applies the same pinned-Pi exception as `dot init --only pi`. Without
# installed dependencies (CI, a fresh machine) this warns and skips.
lint_pi_packages() {
  local output

  if ! command_exists pnpm || ! pi_dependencies_present; then
    print_warning "Skipping Pi package checks: run 'dot init --only pi' to install their dependencies"
    return 0
  fi
  if ! output="$(PNPM_CONFIG_MINIMUM_RELEASE_AGE_EXCLUDE="$PI_MINIMUM_RELEASE_AGE_EXCLUDE" \
    NODE_NO_WARNINGS=1 pnpm --dir "$PI_PACKAGE_DIR" run check 2>&1)"; then
    printf '%s\n' "$output" >&2
    print_error "Pi package checks failed"
    return 1
  fi
  print_success "Pi packages type-check and pass their tests"
}
