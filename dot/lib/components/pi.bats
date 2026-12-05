#!/usr/bin/env bats
# Test the Pi install decision without running real package or runtime commands.
# shellcheck disable=SC2329 # the component and pnpm helper call these stubs

setup() {
  load "../../tests/test-helpers"
  use_temporary_home
  # A fake stow directory: bin/dot would make STOW_DIR read-only, so load only the needed files.
  STOW_DIR="$DOT_TEST_TMP/stow"
  DOT_LIB_DIR="$DOT_TEST_ROOT/lib"
  # shellcheck source=../terminal-output.sh
  source "$DOT_TEST_ROOT/lib/terminal-output.sh"
  # shellcheck source=../platform.sh
  source "$DOT_TEST_ROOT/lib/platform.sh"
  # shellcheck source=../component-registry.sh
  source "$DOT_TEST_ROOT/lib/component-registry.sh"
  # shellcheck source=pnpm.sh
  source "$DOT_TEST_ROOT/lib/components/pnpm.sh"
  # shellcheck source=pi.sh
  source "$DOT_TEST_ROOT/lib/components/pi.sh"
  # On a devbox with an egress firewall, platform.sh defines its own sfw wrapper,
  # which replaces the stub below and runs the real sfw. Put the stub back.
  sfw() { stub_sfw "$@"; }

  stamp="$PI_PACKAGE_DIR/node_modules/.dot-install-fingerprint"
  mpl_build="$PI_PACKAGE_DIR/agent/extensions/mpl/node_modules/mpl/dist/browser/index.js"
  browse_extension="$PI_PACKAGE_DIR/agent/extensions/git-browse"
  install_log="$DOT_TEST_TMP/installs"
  mkdir -p "$PI_PACKAGE_DIR/agent/extensions/mpl" "$browse_extension"
  printf '%s\n' '{"devDependencies":{"@earendil-works/pi-coding-agent":"1.7.0"}}' >"$PI_PACKAGE_DIR/package.json"
  printf '%s\n' '{"dependencies":{"mpl":"1.0.0"}}' >"$PI_PACKAGE_DIR/agent/extensions/mpl/package.json"
  printf '%s\n' '{"devDependencies":{"typescript":"5.9.2"}}' >"$browse_extension/package.json"
  printf 'lockfileVersion: 9\n' >"$PI_PACKAGE_DIR/pnpm-lock.yaml"
  printf 'packages: ["agent/extensions/*"]\n' >"$PI_PACKAGE_DIR/pnpm-workspace.yaml"

  # These tests cover the dependency install. pi-settings.bats and pi-mcp.bats cover the syncs.
  pi_sync_settings() { :; }
  pi_sync_mcp() { :; }
}

teardown() {
  cleanup_dot_test
}

node() { printf '%s\n' "${test_node_version:-v24.18.0}"; }
pnpm() { printf '%s\n' "${test_pnpm_version:-12.3.4}"; }

# stub_sfw: the sfw stub; setup makes sfw call it.
stub_sfw() {
  [[ "$*" == 'pnpm install' && "$PWD" == "$PI_PACKAGE_DIR" && "$NPM_CONFIG_IGNORE_SCRIPTS" == false ]] || return 1
  printf '%s\n' "$PNPM_CONFIG_MINIMUM_RELEASE_AGE_EXCLUDE" | jq -e '
    length == 8 and
    all(.[]; test("^@earendil-works/pi-[a-z-]+@1[.]7[.]0$")) and
    index("@earendil-works/pi-coding-agent@1.7.0") != null
  ' >/dev/null || return 1
  printf 'install\n' >>"$install_log"
  if [[ "${fail_install:-0}" == 1 ]]; then
    return 1
  fi
  if [[ "${rewrite_lock:-0}" == 1 ]]; then
    printf '# updated by install\n' >>pnpm-lock.yaml
  fi
  mkdir -p node_modules/@earendil-works/pi-coding-agent "$browse_extension/node_modules/typescript" "${mpl_build%/*}" || return 1
  printf '{}\n' >node_modules/@earendil-works/pi-coding-agent/package.json || return 1
  printf '{}\n' >"$browse_extension/node_modules/typescript/package.json" || return 1
  printf '{}\n' >"${mpl_build%/dist/*}/package.json" || return 1
  if [[ "${omit_build:-0}" != 1 ]]; then
    touch "$mpl_build" || return 1
  fi
}

@test "Pi skips an unchanged install even if pnpm rewrote the lockfile on the first run" {
  rewrite_lock=1 component_pi_install
  [ -s "$stamp" ]

  run component_pi_install
  [ "$status" -eq 0 ]
  [[ "$output" == *'Pi extension dependencies are current'* ]] || false
  [ "$(grep -c '^install$' "$install_log")" -eq 1 ]
}

@test "Pi reinstalls for changed inputs and for added or deleted extension manifests" {
  component_pi_install
  local input
  for input in pnpm-lock.yaml pnpm-workspace.yaml package.json agent/extensions/git-browse/package.json; do
    printf '\n' >>"$PI_PACKAGE_DIR/$input"
    component_pi_install
  done
  mkdir "$PI_PACKAGE_DIR/agent/extensions/extra"
  printf '{}\n' >"$PI_PACKAGE_DIR/agent/extensions/extra/package.json"
  component_pi_install
  rm "$PI_PACKAGE_DIR/agent/extensions/extra/package.json"
  component_pi_install
  [ "$(grep -c '^install$' "$install_log")" -eq 7 ]
}

@test "Pi reinstalls when the tracked pnpm policy is added, edited, or removed" {
  component_pi_install
  local policy="$STOW_DIR/runtime-policy/.config/pnpm/config.yaml"
  mkdir -p "${policy%/*}"
  printf 'minimumReleaseAge: 7200\n' >"$policy"
  component_pi_install
  printf 'minimumReleaseAge: 14400\n' >"$policy"
  component_pi_install
  rm "$policy"
  component_pi_install
  [ "$(grep -c '^install$' "$install_log")" -eq 4 ]
}

@test "Pi reinstalls when the Node or pnpm version changes" {
  component_pi_install
  test_node_version=v24.19.0
  component_pi_install
  test_pnpm_version=12.3.5
  component_pi_install
  [ "$(grep -c '^install$' "$install_log")" -eq 3 ]
}

@test "Pi reinstalls when a direct dependency or the mpl build is missing" {
  component_pi_install
  rm "$browse_extension/node_modules/typescript/package.json"
  component_pi_install
  [ -f "$browse_extension/node_modules/typescript/package.json" ]
  rm "$mpl_build"
  component_pi_install
  [ -f "$mpl_build" ]
  [ "$(grep -c '^install$' "$install_log")" -eq 3 ]
}

@test "Pi removes the previous stamp when install fails" {
  component_pi_install
  printf '# changed\n' >>"$PI_PACKAGE_DIR/pnpm-lock.yaml"
  fail_install=1 run component_pi_install
  [ "$status" -ne 0 ]
  [ ! -e "$stamp" ]
}

@test "Pi does not write a stamp when pnpm succeeds without the mpl build" {
  omit_build=1 run component_pi_install
  [ "$status" -ne 0 ]
  [[ "$output" == *'mpl is not built after install'* ]] || false
  [ ! -e "$stamp" ]
}

@test "Pi does not write a stamp when sfw is missing even if dependencies are present" {
  component_pi_install
  rm "$stamp"
  command_exists() { [[ "$1" != sfw ]] && command -v "$1" >/dev/null 2>&1; }

  run component_pi_install
  [ "$status" -eq 0 ]
  [[ "$output" == *'until sfw is installed'* ]] || false
  [ ! -e "$stamp" ]
  [ "$(grep -c '^install$' "$install_log")" -eq 1 ]
}
