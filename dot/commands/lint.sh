# shellcheck shell=bash
# dot lint: shellcheck, shfmt, and the bats tests, at the versions pinned in .mise.toml.

cmd_lint_usage() {
  cat <<EOF
${BOLD}USAGE${RESET}
  dot lint

Run shellcheck and shfmt over dot's shell code, then every *.bats test under
dot/, then the Pi extension tests (stow/pi/.pi/agent/extensions/*/test/) when
Node can run TypeScript. Style comes from .shellcheckrc and .editorconfig. The
pre-push hook and CI run this.
EOF
}

# lint_tool TOOL ARGS...: run a tool at the version pinned in .mise.toml.
# mise only puts those tools on PATH inside the repository in an activated
# shell, so run them through `mise exec` from the repository. That also covers
# Git hooks, GUI clients, and running dot from another directory.
lint_tool() {
  (cd "$DOTFILES_DIR" && mise exec -- "$@")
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
    "$DOT_ROOT"/commands/*.sh
    "$DOT_ROOT"/tests/*.bash
    "$DOT_ROOT"/tests/headless-ubuntu
    "$DOTFILES_DIR"/.githooks/*
  )
  tests=("$DOT_ROOT"/lib/*.bats "$DOT_ROOT"/lib/components/*.bats "$DOT_ROOT"/commands/*.bats)

  lint_tool shellcheck "${files[@]}" "${tests[@]}" || return 1
  lint_tool shfmt --diff "${files[@]}" "${tests[@]}" || {
    print_error "Formatting differs; run: mise exec -- shfmt --write dot .githooks"
    return 1
  }
  lint_tool bats "${tests[@]}" || {
    print_error "bats tests failed"
    return 1
  }
  print_success "Shell code is clean and tests pass"
  lint_pi_extensions || return 1
  lint_pi_packages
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
