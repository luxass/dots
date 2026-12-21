# shellcheck shell=bash
# Part of the pi component (pi.sh sources this file): shared MCP servers.
# Each machine keeps a real mcp.json. Dot adds the shared servers for this OS
# and removes the ones it added that the shared file dropped.
# Only macOS gets executor. Linux desktop tools can be skipped.

readonly PI_SHARED_MCP="$PI_PACKAGE_DIR/agent/mcp.shared.json"

pi_mcp_file() { printf '%s/mcp.json\n' "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"; }

# The server names dot added from the shared file, so it removes only those.
pi_mcp_record() { printf '%s/pi-mcp-servers.json\n' "$STATE_DIR"; }

pi_shared_mcp_valid() {
  jq -e '(.mcpServers | type == "object") and ((.macosMcpServers // {}) | type == "object")' "$1" >/dev/null 2>&1
}

# pi_mcp_wanted SHARED OS FILE OWNED: on Linux, only add available tools.
# Leave local definitions alone. Keep an existing managed entry unchanged
# when its binary is temporarily absent, without losing the ownership record.
pi_mcp_wanted() {
  local computer=false browse=false
  if [[ "$2" == linux ]]; then
    command_exists cua-driver && computer=true
    [[ -x "$BROWSE_BIN" ]] && browse=true
  fi
  jq -c --arg os "$2" --slurpfile current "$3" --argjson owned "$4" \
    --argjson computer "$computer" --argjson browse "$browse" '
    if $os == "darwin" then .mcpServers + (.macosMcpServers // {})
    else
      ($current[0].mcpServers // {}) as $local
      | {computer: $computer, browse: $browse} as $available
      | .mcpServers | with_entries(
          .key as $k
          | if ($available | has($k) | not) then .
            elif ($local | has($k)) and ($owned | index($k)) == null then empty
            elif $available[$k] then .
            elif ($local | has($k)) then .value = $local[$k]
            else empty end)
    end' "$1"
}

# pi_mcp_owned RECORD: the server names dot added before, as a JSON list.
pi_mcp_owned() {
  if [[ -f "$1" ]]; then
    jq -c '.servers // []' "$1"
  else
    printf '[]\n'
  fi
}

# jq over a local mcp.json with $want (shared servers) and $owned (names dot
# added): drop owned servers the shared file no longer has, then set every
# shared server. A shared entry replaces the local one, except a local
# "enabled" that the shared entry does not set: turning a server off stays.
# shellcheck disable=SC2016 # jq variables, not shell ones
readonly PI_JQ_MCP_MERGE='
  ($owned - ($want | keys)) as $dropped
  | (.mcpServers // {}) as $local
  | .mcpServers = (
      ($local | with_entries(select(.key as $k | ($dropped | index($k)) == null)))
      + ($want | with_entries(.key as $k | .value = (.value
          + (if ($local[$k] | type) == "object" and ($local[$k] | has("enabled")) and (.value | has("enabled") | not)
             then {enabled: $local[$k].enabled} else {} end))))
    )'

# pi_mcp_merged FILE WANT OWNED: print FILE with the shared servers applied.
pi_mcp_merged() {
  jq --argjson want "$2" --argjson owned "$3" "$PI_JQ_MCP_MERGE" "$1"
}

# pi_sync_mcp FILE SHARED RECORD OS: make FILE local and apply the shared servers.
pi_sync_mcp() {
  local file="$1" shared="$2" record="$3" os="$4" want owned backup was_link=false

  if ! pi_shared_mcp_valid "$shared"; then
    print_error "Shared MCP servers are invalid: $(pretty_path "$shared")"
    return 1
  fi
  [[ -L "$file" && -e "$file" ]] && was_link=true
  pi_ensure_local_json "$file" '.' || return 1
  mkdir -p "$(dirname "$record")" || return 1
  # A copy of the old repository link holds only shared servers, so dot owns all
  # of them; on Linux that drops the macOS-only ones. Otherwise the first run
  # removes nothing.
  if [[ "$was_link" == true && ! -f "$record" ]]; then
    pi_write_json_atomically "$record" '{servers: ((.mcpServers // {}) | keys)}' "$file" || return 1
  fi

  owned="$(pi_mcp_owned "$record")" || return 1
  want="$(pi_mcp_wanted "$shared" "$os" "$file" "$owned")" || return 1
  if ! pi_mcp_merged "$file" "$want" "$owned" | jq -e --slurpfile current "$file" '. == $current[0]' >/dev/null; then
    backup="$BACKUP_ROOT/$DOT_RUN_ID/${file#"$HOME"/}"
    if ! mkdir -p "$(dirname "$backup")" || ! cp -p "$file" "$backup"; then
      print_error "Could not back up $(pretty_path "$file")"
      return 1
    fi
    pi_write_json_atomically "$file" --argjson want "$want" --argjson owned "$owned" "$PI_JQ_MCP_MERGE" "$file" || {
      print_error "Could not apply shared MCP servers; $(pretty_path "$file") is unchanged"
      return 1
    }
    print_success "Applied shared MCP servers (backup: $(pretty_path "$backup"))"
  fi
  # shellcheck disable=SC2016 # $want is a jq variable, not a shell one
  pi_write_json_atomically "$record" --argjson want "$want" -n '{servers: ($want | keys)}' || return 1
  print_success "MCP servers match the shared file"
}

# pi_check_mcp FILE SHARED RECORD OS: report drift without changing anything.
pi_check_mcp() {
  local file="$1" shared="$2" record="$3" os="$4" want owned list

  if ! pi_shared_mcp_valid "$shared"; then
    print_error "Shared MCP servers are invalid: $(pretty_path "$shared")"
    return 1
  fi
  if [[ -L "$file" || ! -f "$file" ]]; then
    print_warning "MCP servers are not a local file yet; run 'dot init --only pi'"
    return 0
  fi
  owned="$(pi_mcp_owned "$record")" || return 1
  want="$(pi_mcp_wanted "$shared" "$os" "$file" "$owned")" || return 1
  if pi_mcp_merged "$file" "$want" "$owned" | jq -e --slurpfile current "$file" '. == $current[0]' >/dev/null; then
    print_success "MCP servers match the shared file"
  else
    print_warning "MCP servers differ from the shared file; run 'dot update --only pi'"
  fi
  list="$(jq -r --argjson want "$want" '((.mcpServers // {}) | keys) as $have | ($want | keys) - $have | join(" ")' "$file")"
  [[ -z "$list" ]] || print_warning "dot update will add MCP servers: $list"
  list="$(jq -r --argjson want "$want" --argjson owned "$owned" \
    '(($owned - ($want | keys)) - (($owned - ($want | keys)) - ((.mcpServers // {}) | keys))) | join(" ")' "$file")"
  [[ -z "$list" ]] || print_warning "dot update will remove MCP servers: $list"
  list="$(jq -r --argjson want "$want" --argjson owned "$owned" \
    '((.mcpServers // {}) | keys) - ($want | keys) - $owned | join(" ")' "$file")"
  [[ -z "$list" ]] || print_info "Local extra MCP servers (kept): $list"
  return 0
}
