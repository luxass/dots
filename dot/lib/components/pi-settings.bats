#!/usr/bin/env bats
# Shared Pi settings: dot keeps ~/.pi/agent/settings.json local to each machine,
# copies the shared settings into it, and installs shared packages. It removes
# only the packages it installed itself (the record in the state directory).
# Stub pi and sfw commands edit a temporary settings file like the real ones and
# log every call, so these tests never touch the real ~/.pi or the network.

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test

  export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
  settings="$PI_CODING_AGENT_DIR/settings.json"
  shared="$DOT_TEST_TMP/settings.shared.json"
  record="$STATE_DIR/pi-packages.json"
  export PI_STUB_LOG="$DOT_TEST_TMP/pi-calls"
  mkdir -p "$PI_CODING_AGENT_DIR" "$DOT_TEST_TMP/bin"
  : >"$PI_STUB_LOG"

  # pi install SOURCE adds SOURCE; pi remove SOURCE drops entries with that source.
  cat >"$DOT_TEST_TMP/bin/pi" <<'STUB'
#!/bin/bash
file="$PI_CODING_AGENT_DIR/settings.json"
printf 'pi %s age=%s\n' "$*" "${NPM_CONFIG_MIN_RELEASE_AGE:-unset}" >>"$PI_STUB_LOG"
[[ "$1 $2" != "install ${PI_STUB_FAIL:-}" ]] || exit 1
tmp="$(mktemp)"
case "$1" in
  install) jq --arg s "$2" '.packages = ((.packages // []) + [$s])' "$file" >"$tmp" ;;
  remove) jq --arg s "$2" '.packages |= map(select((if type == "string" then . else .source end) != $s))' "$file" >"$tmp" ;;
  *) exit 0 ;;
esac
mv "$tmp" "$file"
STUB
  cat >"$DOT_TEST_TMP/bin/sfw" <<'STUB'
#!/bin/bash
printf 'sfw ' >>"$PI_STUB_LOG"
exec "$@"
STUB
  chmod +x "$DOT_TEST_TMP/bin/pi" "$DOT_TEST_TMP/bin/sfw"
  PATH="$DOT_TEST_TMP/bin:$PATH"

  write_shared '{"theme":"latte","notices":{"cacheMisses":true}}' '["npm:a","npm:b"]'
}

teardown() {
  cleanup_dot_test
}

# write_shared SETTINGS PACKAGES: the tracked shared file.
write_shared() {
  printf '{"settings":%s,"packages":%s}\n' "$1" "$2" >"$shared"
}

sync() {
  pi_sync_settings "$settings" "$shared" "$record"
}

@test "a link into the repository becomes a local copy without the shared deviceId" {
  local repo_file="$DOT_TEST_TMP/repo-settings.json"
  printf '{"deviceId":"shared-id","defaultModel":"opus","packages":["npm:a","npm:b"]}\n' >"$repo_file"
  ln -s "$repo_file" "$settings"

  sync

  [ ! -L "$settings" ]
  [ "$(jq -r .defaultModel "$settings")" = opus ]
  # Pi creates a new deviceId on first use.
  [ "$(jq 'has("deviceId")' "$settings")" = false ]
  [ "$(jq -r .deviceId "$repo_file")" = shared-id ]
}

@test "a dead link or a missing file becomes new local settings with the shared values" {
  ln -s "$DOT_TEST_TMP/gone.json" "$settings"
  sync
  [ ! -L "$settings" ]
  [ "$(jq -r .theme "$settings")" = latte ]
  [ "$(jq -c .packages "$settings")" = '["npm:a","npm:b"]' ]

  rm "$settings"
  sync
  [ "$(jq -r .theme "$settings")" = latte ]
}

@test "shared settings win, objects merge, and local keys stay" {
  printf '{"theme":"mocha","defaultModel":"opus","notices":{"local":true},"packages":["npm:a","npm:b"]}\n' >"$settings"

  sync

  [ "$(jq -r .theme "$settings")" = latte ]
  [ "$(jq -r .defaultModel "$settings")" = opus ]
  [ "$(jq -c .notices "$settings")" = '{"local":true,"cacheMisses":true}' ]
  [ -f "$BACKUP_ROOT/$DOT_RUN_ID/.pi/agent/settings.json" ]
}

@test "the tracked Pi settings select Crow Astra and keep the local device ID" {
  jq '.packages = []' "$PI_SHARED_SETTINGS" >"$shared"
  printf '{"defaultProvider":"openai","defaultModel":"old","deviceId":"local-id"}\n' >"$settings"

  sync

  [ "$(jq -r .defaultProvider "$settings")" = crow ]
  [ "$(jq -r .defaultModel "$settings")" = gpt-6.3-astra ]
  [ "$(jq -r .deviceId "$settings")" = local-id ]
}

@test "missing shared packages install through sfw with the scoped age exception" {
  printf '{"packages":["npm:a"]}\n' >"$settings"

  sync

  grep -qx 'sfw pi install npm:b age=0' "$PI_STUB_LOG"
  [ "$(jq -c .packages "$settings")" = '["npm:a","npm:b"]' ]
  # Only npm:b is dot's: npm:a was installed before dot ran.
  [ "$(jq -c .packages "$record")" = '["npm:b"]' ]
}

@test "the first run removes nothing, even packages outside the shared list" {
  printf '{"packages":["npm:a","npm:b","npm:mine"]}\n' >"$settings"

  sync

  [ "$(grep -c 'remove' "$PI_STUB_LOG")" = 0 ]
  [ "$(jq -c .packages "$settings")" = '["npm:a","npm:b","npm:mine"]' ]
  [ "$(jq -c .packages "$record")" = '[]' ]
}

@test "a package dot installed is removed when the shared list drops it; local extras stay" {
  printf '{"packages":["npm:mine"]}\n' >"$settings"
  sync
  [ "$(jq -c .packages "$record")" = '["npm:a","npm:b"]' ]
  write_shared '{"theme":"latte"}' '["npm:a"]'

  sync

  grep -qx 'pi remove npm:b age=unset' "$PI_STUB_LOG"
  [ "$(jq -c .packages "$settings")" = '["npm:mine","npm:a"]' ]
  [ "$(jq -c .packages "$record")" = '["npm:a"]' ]
}

@test "a package you installed yourself stays when the shared list drops it" {
  # npm:b was installed by hand before the shared list named it.
  printf '{"packages":["npm:b"]}\n' >"$settings"
  sync
  [ "$(jq -c .packages "$record")" = '["npm:a"]' ]
  write_shared '{"theme":"latte"}' '[]'

  sync

  grep -qx 'pi remove npm:a age=unset' "$PI_STUB_LOG"
  [ "$(grep -c 'remove npm:b' "$PI_STUB_LOG")" = 0 ]
  [ "$(jq -c .packages "$settings")" = '["npm:b"]' ]
  [ "$(jq -c .packages "$record")" = '[]' ]
}

@test "a record from an older dot, which lists every shared package, still removes them" {
  printf '{"packages":["npm:a","npm:b"]}\n' >"$settings"
  mkdir -p "$(dirname "$record")"
  printf '{"packages":["npm:a","npm:b"]}\n' >"$record"
  write_shared '{"theme":"latte"}' '["npm:a"]'

  sync

  grep -qx 'pi remove npm:b age=unset' "$PI_STUB_LOG"
  [ "$(jq -c .packages "$record")" = '["npm:a"]' ]
}

@test "an object entry with filters counts as installed and is kept as is" {
  printf '{"packages":[{"source":"npm:a","skills":[]},"npm:b"]}\n' >"$settings"

  sync

  [ "$(grep -c 'install' "$PI_STUB_LOG")" = 0 ]
  [ "$(jq -c '.packages[0]' "$settings")" = '{"source":"npm:a","skills":[]}' ]
}

@test "a second run changes nothing and calls nothing" {
  printf '{"theme":"mocha","packages":["npm:a"]}\n' >"$settings"
  sync
  cp "$settings" "$DOT_TEST_TMP/after-first"
  : >"$PI_STUB_LOG"

  run sync
  [ "$status" -eq 0 ]
  [ ! -s "$PI_STUB_LOG" ]
  cmp -s "$settings" "$DOT_TEST_TMP/after-first"
  [[ "$output" != *"Applied shared Pi settings"* ]] || false
}

@test "invalid shared or local JSON fails and leaves the local file unchanged" {
  printf '{"theme":"mocha","packages":[]}\n' >"$settings"
  cp "$settings" "$DOT_TEST_TMP/before"

  printf '{"settings":[],"packages":"npm:a"}\n' >"$shared"
  assert_fails sync
  cmp -s "$settings" "$DOT_TEST_TMP/before"

  write_shared '{"theme":"latte"}' '["npm:a"]'
  printf 'not json\n' >"$settings"
  assert_fails sync
  [ "$(cat "$settings")" = "not json" ]
  [ ! -s "$PI_STUB_LOG" ]
}

@test "a failed install removes nothing and keeps what dot installed before it" {
  printf '{"packages":[]}\n' >"$settings"
  sync
  write_shared '{"theme":"latte"}' '["npm:a","npm:c","npm:d"]'
  : >"$PI_STUB_LOG"

  PI_STUB_FAIL=npm:d assert_fails sync

  # npm:b left the shared list, but nothing is removed after a failed install.
  [ "$(grep -c 'remove' "$PI_STUB_LOG")" = 0 ]
  # npm:c installed before the failure, so dot owns it already.
  [ "$(jq -c .packages "$record")" = '["npm:a","npm:b","npm:c"]' ]

  sync
  grep -qx 'pi remove npm:b age=unset' "$PI_STUB_LOG"
  [ "$(jq -c .packages "$record")" = '["npm:a","npm:c","npm:d"]' ]
}

@test "doctor reports planned installs, removals, and extras without changing anything" {
  printf '{"packages":["npm:mine"]}\n' >"$settings"
  sync
  write_shared '{"theme":"dark"}' '["npm:a","npm:c"]'
  cp "$settings" "$DOT_TEST_TMP/before"
  : >"$PI_STUB_LOG"

  run pi_check_settings "$settings" "$shared" "$record"
  [ "$status" -eq 0 ]
  [[ "$output" == *"differ from the shared file"* ]] || false
  [[ "$output" == *"will install Pi packages: npm:c"* ]] || false
  [[ "$output" == *"will remove Pi packages: npm:b"* ]] || false
  [[ "$output" == *"Local extra Pi packages (kept): npm:mine"* ]] || false
  cmp -s "$settings" "$DOT_TEST_TMP/before"
  [ ! -s "$PI_STUB_LOG" ]
}

@test "Stow never deploys either Pi settings file" {
  run stow_sources
  [ "$status" -eq 0 ]
  [[ "$output" != *".pi/agent/settings.json"* ]] || false
  [[ "$output" != *".pi/agent/settings.shared.json"* ]] || false
}
