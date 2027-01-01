#!/usr/bin/env bats
# browse: curl is a stub that writes a fake installer. The fake installer records its
# arguments and puts a fake browse in the temporary ~/.local/bin.
# shellcheck disable=SC2329 # browse functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  # Another program named browse comes first on PATH, as on Ubuntu. It must never
  # count as the installed browse.
  mkdir -p "$DOT_TEST_TMP/system-bin"
  printf '#!/bin/bash\necho "some other browse"\n' >"$DOT_TEST_TMP/system-bin/browse"
  chmod +x "$DOT_TEST_TMP/system-bin/browse"
  PATH="$DOT_TEST_TMP/system-bin:$PATH"
  installer_log="$DOT_TEST_TMP/installer-args"
  pair_list_output="No paired browsers"
  export installer_log pair_list_output
}

teardown() {
  cleanup_dot_test
}

# stub_browse_download: curl writes an installer that creates a fake browse.
stub_browse_download() {
  curl() {
    local output=""
    while [[ "$#" -gt 0 ]]; do
      if [[ "$1" == -o ]]; then
        output="$2"
        shift
      fi
      shift
    done
    [[ -n "$output" ]] || return 1
    cat >"$output" <<'INSTALLER'
printf '%s\n' "$@" >"$installer_log"
printf '%s\n' "${XDG_BIN_HOME:-unset}" >>"$installer_log"
mkdir -p "$HOME/.local/bin"
cat >"$HOME/.local/bin/browse" <<'BROWSE'
#!/bin/bash
case "$1" in
  --version) echo "browse 1.0.0" ;;
  pair) printf '%s\n' "$pair_list_output" ;;
esac
BROWSE
chmod +x "$HOME/.local/bin/browse"
INSTALLER
  }
}

@test "Linux desktops select browse and fonts without a display probe" {
  local platform
  for platform in ubuntu arch; do
    use_platform_for_test "$platform"
    component_runs_here browse
    component_runs_here fonts
  done
}

@test "browse install downloads the installer to a file and runs it with --no-setup only" {
  stub_browse_download
  XDG_BIN_HOME="$DOT_TEST_TMP/elsewhere" component_browse_install

  [ -x "$HOME/.local/bin/browse" ]
  [ "$(sed -n 1p "$installer_log")" = "--no-setup" ]
  # XDG_BIN_HOME would move the binary out of ~/.local/bin, so dot unsets it.
  [ "$(sed -n 2p "$installer_log")" = "unset" ]
  [ "$(wc -l <"$installer_log" | tr -d ' ')" = 2 ]
}

@test "browse install and update leave an existing browse alone" {
  stub_browse_download
  component_browse_install
  rm "$installer_log"

  component_browse_install
  # dot update runs the install step: browse has no update step of its own.
  [ "$(component_phase_function browse update)" = component_browse_install ]
  "$(component_phase_function browse update)"
  [ ! -e "$installer_log" ]
}

@test "browse install fails when the download fails and leaves no temporary files" {
  curl() { return 22; }
  local before
  before="$(find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'dot-browse.*' 2>/dev/null | wc -l)"

  assert_fails component_browse_install
  [ ! -e "$HOME/.local/bin/browse" ]
  [ "$(find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'dot-browse.*' 2>/dev/null | wc -l)" = "$before" ]
}

@test "browse check fails when browse is missing" {
  run component_browse_check
  [ "$status" -ne 0 ]
  [[ "$output" == *"dot init --only browse"* ]] || false
}

@test "browse check warns until a browser is paired, without failing" {
  stub_browse_download
  component_browse_install

  run component_browse_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"no paired browser"* ]] || false

  pair_list_output="chrome-macbook  Chrome  connected"
  run component_browse_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"paired with a browser"* ]] || false
}

@test "browse pending asks for a pairing until a browser is paired" {
  probe_person_step browse
  [ "$PERSON_STEP_STATE" = "done" ]

  stub_browse_download
  component_browse_install
  probe_person_step browse
  [ "$PERSON_STEP_STATE" = pending ]

  pair_list_output="chrome-macbook  Chrome  connected"
  probe_person_step browse
  [ "$PERSON_STEP_STATE" = "done" ]

  printf '#!/bin/bash\nexit 1\n' >"$HOME/.local/bin/browse"
  probe_person_step browse
  [ "$PERSON_STEP_STATE" = unknown ]
}
