#!/usr/bin/env bats
# Shared MCP servers: dot keeps ~/.pi/agent/mcp.json local to each machine, adds
# the shared servers for this OS, and removes only servers it added before.
# Everything runs in a temporary HOME; the real ~/.pi is never touched.

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test

  export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
  mcp="$PI_CODING_AGENT_DIR/mcp.json"
  shared="$DOT_TEST_TMP/mcp.shared.json"
  record="$STATE_DIR/pi-mcp-servers.json"
  mkdir -p "$PI_CODING_AGENT_DIR"

  write_shared '{"web":{"url":"https://web.example/mcp"}}' '{"desk":{"command":"desk","args":["mcp"]}}'
}

teardown() {
  cleanup_dot_test
}

# write_shared SERVERS MACOS_SERVERS: the tracked shared file.
write_shared() {
  printf '{"mcpServers":%s,"macosMcpServers":%s}\n' "$1" "$2" >"$shared"
}

sync_on() {
  pi_sync_mcp "$mcp" "$shared" "$record" "$1"
}

servers() {
  jq -c '.mcpServers | keys' "$mcp"
}

# shellcheck disable=SC2329 # pi_mcp_wanted calls the stub
use_desktop_servers() {
  cp "$PI_SHARED_MCP" "$shared"
  command_exists() {
    if [ "$1" = cua-driver ]; then
      [ -e "$DOT_TEST_TMP/driver" ]
    else
      command -v "$1" >/dev/null
    fi
  }
}

@test "Linux adds available desktop tools once and keeps them when temporarily missing" {
  use_desktop_servers
  sync_on linux
  [ "$(servers)" = '[]' ]
  mkdir -p "${BROWSE_BIN%/*}"
  touch "$BROWSE_BIN"
  chmod +x "$BROWSE_BIN"
  sync_on linux
  [ "$(servers)" = '["browse"]' ]
  touch "$DOT_TEST_TMP/driver"
  sync_on linux
  [ "$(servers)" = '["browse","computer"]' ]
  cp "$mcp" "$DOT_TEST_TMP/before"
  chmod -x "$BROWSE_BIN"
  rm "$DOT_TEST_TMP/driver"
  sync_on linux
  cmp "$mcp" "$DOT_TEST_TMP/before"
  [ "$(jq -c .servers "$record")" = '["browse","computer"]' ]
}

@test "Linux does not claim a local desktop server and macOS retains executor" {
  use_desktop_servers
  printf '{"mcpServers":{"computer":{"command":"local"}}}\n' >"$mcp"
  touch "$DOT_TEST_TMP/driver"
  sync_on linux
  [ "$(jq -r .mcpServers.computer.command "$mcp")" = local ]
  [ "$(jq -c .servers "$record")" = '[]' ]
  sync_on darwin
  [ "$(servers)" = '["browse","computer","executor"]' ]
}

@test "macOS gets shared and macOS-only servers; Linux gets only the shared ones" {
  sync_on darwin
  [ "$(servers)" = '["desk","web"]' ]

  rm "$mcp" "$record"
  sync_on linux
  [ "$(servers)" = '["web"]' ]
}

@test "a link into the repository becomes a local copy, and Linux drops the macOS-only servers" {
  local repo_file="$DOT_TEST_TMP/repo-mcp.json"
  printf '{"mcpServers":{"web":{"url":"https://web.example/mcp"},"desk":{"command":"desk"}}}\n' >"$repo_file"
  ln -s "$repo_file" "$mcp"

  sync_on linux

  [ ! -L "$mcp" ]
  [ "$(servers)" = '["web"]' ]
  [ "$(jq -c '.mcpServers | keys' "$repo_file")" = '["desk","web"]' ]
}

@test "a dead link or a missing file becomes a new file with the shared servers" {
  ln -s "$DOT_TEST_TMP/gone.json" "$mcp"
  sync_on darwin
  [ ! -L "$mcp" ]
  [ "$(servers)" = '["desk","web"]' ]
}

@test "the first run on a local file removes nothing; local servers and other keys stay" {
  printf '{"autoEnableCodemode":false,"mcpServers":{"mine":{"url":"https://mine/mcp"},"old":{"url":"x"}}}\n' >"$mcp"

  sync_on darwin

  [ "$(servers)" = '["desk","mine","old","web"]' ]
  [ "$(jq -r .autoEnableCodemode "$mcp")" = false ]
}

@test "a server dropped from the shared file is removed; local servers stay" {
  printf '{"mcpServers":{"mine":{"url":"https://mine/mcp"}}}\n' >"$mcp"
  sync_on darwin
  write_shared '{"web":{"url":"https://web.example/mcp"}}' '{}'

  sync_on darwin

  [ "$(servers)" = '["mine","web"]' ]
  [ "$(jq -c .servers "$record")" = '["web"]' ]
}

@test "the shared entry wins, but a local enabled: false stays" {
  printf '{"mcpServers":{"web":{"url":"https://old/mcp","enabled":false,"stale":1}}}\n' >"$mcp"

  sync_on linux

  [ "$(jq -c .mcpServers.web "$mcp")" = '{"url":"https://web.example/mcp","enabled":false}' ]
}

@test "a second run changes nothing" {
  printf '{"mcpServers":{"mine":{"url":"https://mine/mcp"}}}\n' >"$mcp"
  sync_on darwin
  cp "$mcp" "$DOT_TEST_TMP/after-first"

  run sync_on darwin
  [ "$status" -eq 0 ]
  cmp -s "$mcp" "$DOT_TEST_TMP/after-first"
  [[ "$output" != *"Applied shared MCP servers"* ]] || false
}

@test "invalid shared or local JSON fails and leaves the local file unchanged" {
  printf '{"mcpServers":{}}\n' >"$mcp"
  cp "$mcp" "$DOT_TEST_TMP/before"
  printf '{"mcpServers":[]}\n' >"$shared"
  assert_fails sync_on darwin
  cmp -s "$mcp" "$DOT_TEST_TMP/before"

  write_shared '{}' '{}'
  printf 'not json\n' >"$mcp"
  assert_fails sync_on darwin
  [ "$(cat "$mcp")" = "not json" ]
}

@test "doctor reports planned additions, removals, and extras without changing anything" {
  printf '{"mcpServers":{"mine":{"url":"https://mine/mcp"}}}\n' >"$mcp"
  sync_on darwin
  write_shared '{"new":{"url":"https://new/mcp"}}' '{"desk":{"command":"desk","args":["mcp"]}}'
  cp "$mcp" "$DOT_TEST_TMP/before"

  run pi_check_mcp "$mcp" "$shared" "$record" darwin
  [ "$status" -eq 0 ]
  [[ "$output" == *"differ from the shared file"* ]] || false
  [[ "$output" == *"will add MCP servers: new"* ]] || false
  [[ "$output" == *"will remove MCP servers: web"* ]] || false
  [[ "$output" == *"Local extra MCP servers (kept): mine"* ]] || false
  cmp -s "$mcp" "$DOT_TEST_TMP/before"
}

@test "Stow never deploys either MCP file" {
  run stow_sources
  [ "$status" -eq 0 ]
  [[ "$output" != *".pi/agent/mcp.json"* ]] || false
  [[ "$output" != *".pi/agent/mcp.shared.json"* ]] || false
}
