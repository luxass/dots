# shellcheck shell=bash
# macOS settings: apply macos/defaults.conf with `defaults write`. Writes only
# values that differ, restarts the apps that read them, and reports drift.
define_component macos_defaults optional "macOS settings (defaults)" darwin

readonly MACOS_DEFAULTS_FILE="$DOTFILES_DIR/macos/defaults.conf"

# macos_defaults_entries FILE: print each setting as DOMAIN<TAB>KEY<TAB>TYPE<TAB>VALUE.
# Fails on the first malformed line, naming it, so a typo never writes anything.
macos_defaults_entries() {
  local file="$1" line number=0 domain key type value label

  [[ -f "$file" ]] || {
    print_error "macOS settings file is missing: $(pretty_path "$file")"
    return 1
  }
  label="$(pretty_path "$file")"
  while IFS= read -r line || [[ -n "$line" ]]; do
    number=$((number + 1))
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    read -r domain key type value <<<"$line"
    case "$type" in
      bool | int | float | string) ;;
      *)
        print_error "$label:$number: unknown type '$type' (bool, int, float, string)"
        return 1
        ;;
    esac
    if [[ -z "$key" || -z "$value" ]]; then
      print_error "$label:$number: expected DOMAIN KEY TYPE VALUE"
      return 1
    fi
    if ! macos_defaults_normalize "$type" "$value" >/dev/null; then
      print_error "$label:$number: '$value' is not a valid $type"
      return 1
    fi
    printf '%s\t%s\t%s\t%s\n' "$domain" "$key" "$type" "$value"
  done <"$file"
}

# macos_defaults_normalize TYPE VALUE: print VALUE the way `defaults read` shows
# it (bool as 1 or 0, numbers without leading or trailing zeros), or fail if it
# does not fit TYPE.
macos_defaults_normalize() {
  local digits
  case "$1" in
    bool)
      case "$2" in
        true | TRUE | yes | YES | 1) printf '1\n' ;;
        false | FALSE | no | NO | 0) printf '0\n' ;;
        *) return 1 ;;
      esac
      ;;
    int)
      [[ "$2" =~ ^-?[0-9]+$ ]] || return 1
      # 10#: decimal. A bare leading zero would make Bash read 010 as octal 8
      # and reject 08.
      digits="${2#-}"
      if [[ "$2" == -* && "$((10#$digits))" -ne 0 ]]; then
        printf -- '-%d\n' "$((10#$digits))"
      else
        printf '%d\n' "$((10#$digits))"
      fi
      ;;
    float)
      [[ "$2" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || return 1
      awk -v value="$2" 'BEGIN { printf "%g\n", value }'
      ;;
    string) printf '%s\n' "$2" ;;
  esac
}

# macos_defaults_current DOMAIN KEY TYPE: the current value, normalized, or
# nothing when the key is not set.
macos_defaults_current() {
  local value
  value="$(defaults read "$1" "$2" 2>/dev/null)" || return 0
  macos_defaults_normalize "$3" "$value" 2>/dev/null || printf '%s\n' "$value"
}

# macos_defaults_restart_target DOMAIN: the process that must restart to read
# DOMAIN, or nothing when a logout is needed instead.
macos_defaults_restart_target() {
  case "$1" in
    com.apple.dock) printf 'Dock\n' ;;
    com.apple.finder) printf 'Finder\n' ;;
    com.apple.menuextra.clock) printf 'ControlCenter\n' ;;
    com.apple.WindowManager) printf 'WindowManager\n' ;;
    com.apple.screencapture) printf 'SystemUIServer\n' ;;
  esac
}

# macos_defaults_apply FILE: write every setting that differs, then restart
# the apps that read them. A value that does not change after the write is
# locked by a configuration profile; that is a warning, not a failure.
macos_defaults_apply() {
  local entries domain key type value want have restarts="" target changed=0 logout=false failed=0

  entries="$(macos_defaults_entries "$1")" || return 1
  while IFS=$'\t' read -r domain key type value; do
    [[ -n "$domain" ]] || continue
    want="$(macos_defaults_normalize "$type" "$value")"
    have="$(macos_defaults_current "$domain" "$key" "$type")"
    [[ "$have" == "$want" ]] && continue

    if ! defaults write "$domain" "$key" "-$type" "$value"; then
      print_error "Could not write $domain $key"
      failed=1
      continue
    fi
    if [[ "$(macos_defaults_current "$domain" "$key" "$type")" != "$want" ]]; then
      print_warning "$domain $key did not change; a configuration profile may manage it"
      continue
    fi
    print_info "Set $domain $key = $value"
    changed=$((changed + 1))
    target="$(macos_defaults_restart_target "$domain")"
    if [[ -z "$target" ]]; then
      logout=true
    elif [[ " $restarts " != *" $target "* ]]; then
      restarts="$restarts $target"
    fi
  done <<<"$entries"

  for target in $restarts; do
    killall "$target" >/dev/null 2>&1 || true
  done
  if [[ "$changed" -eq 0 ]]; then
    print_success "macOS settings already match"
  else
    print_success "Applied $changed macOS setting(s)${restarts:+; restarted$restarts}"
  fi
  [[ "$logout" == false ]] || print_info "Keyboard and appearance settings apply after you log out and back in"
  return "$failed"
}

# macos_defaults_check FILE: report settings that differ, without changing anything.
macos_defaults_check() {
  local entries domain key type value want have drift=0

  entries="$(macos_defaults_entries "$1")" || return 1
  while IFS=$'\t' read -r domain key type value; do
    [[ -n "$domain" ]] || continue
    want="$(macos_defaults_normalize "$type" "$value")"
    have="$(macos_defaults_current "$domain" "$key" "$type")"
    if [[ "$have" != "$want" ]]; then
      print_warning "$domain $key is ${have:-not set}, expected $value"
      drift=$((drift + 1))
    fi
  done <<<"$entries"
  if [[ "$drift" -eq 0 ]]; then
    print_success "macOS settings match $(pretty_path "$1")"
  else
    print_warning "$drift macOS setting(s) differ; run 'dot update --only macos_defaults'"
  fi
}

# The file is a parameter so tests can pass their own.
component_macos_defaults_install() { macos_defaults_apply "$MACOS_DEFAULTS_FILE"; }

component_macos_defaults_check() { macos_defaults_check "$MACOS_DEFAULTS_FILE"; }
