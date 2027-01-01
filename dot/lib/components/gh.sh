# shellcheck shell=bash
# GitHub CLI: public preferences and extension sources, never authentication.
# Stow links config.yml with --no-folding, so ~/.config/gh stays a real
# directory and authentication files stay local.
define_component gh optional "GitHub CLI extensions"

# DOT_GH_EXTENSIONS_FILE: tests point this at their own list.
readonly GH_EXTENSIONS_FILE="${DOT_GH_EXTENSIONS_FILE:-$STOW_DIR/gh/.config/gh/extensions.txt}"
readonly GH_PREFERENCES_FILE="$STOW_DIR/gh/.config/gh/config.yml"

# gh_extension_sources: print the unique entries of extensions.txt, sorted.
# Comments and whitespace are dropped.
gh_extension_sources() {
  [[ -f "$GH_EXTENSIONS_FILE" ]] || return 0
  awk '{ sub(/#.*/, ""); gsub(/[[:space:]]/, ""); if (length) print }' "$GH_EXTENSIONS_FILE" | sort -u
}

# gh_logged_in: listing and installing extensions needs a GitHub login. A new
# server has none until you run gh auth login, so callers warn instead of failing.
gh_logged_in() {
  if gh auth status >/dev/null 2>&1; then
    return 0
  fi
  print_warning "GitHub CLI is not logged in; run 'gh auth login', then 'dot init --only gh'"
  return 1
}

gh_extensions_missing() {
  local registry installed sources

  registry="$(GH_FORCE_TTY='' NO_COLOR=1 gh extension list)" || return 1
  installed="$(awk -F '\t' 'NF >= 2 { print $2 }' <<<"$registry" | sort -u)" || return 1
  sources="$(gh_extension_sources)" || return 1
  comm -23 <(printf '%s\n' "$sources") <(printf '%s\n' "$installed")
}

component_gh_install() {
  local missing source

  [[ -f "$GH_EXTENSIONS_FILE" ]] || return 0
  if command_exists gh && ! gh_logged_in; then
    return 0
  fi
  if ! command_exists gh || ! command_exists sfw; then
    print_error "GitHub CLI extension setup requires gh and sfw; run 'dot init'"
    return 1
  fi
  missing="$(gh_extensions_missing)" || {
    print_error "Could not read installed GitHub CLI extensions"
    return 1
  }
  [[ -n "$missing" ]] || return 0

  # The sources are on file descriptor 3, so gh cannot swallow them from stdin.
  while IFS= read -r -u 3 source; do
    [[ -n "$source" ]] || continue
    print_info "Installing GitHub CLI extension: $source"
    sfw gh extension install "$source" || {
      print_error "Failed to install GitHub CLI extension: $source"
      return 1
    }
  done 3<<<"$missing"
}

gh_update_extensions() {
  local sources source

  command_exists gh || return 0
  # component_gh_install already warned about a missing login.
  gh auth status >/dev/null 2>&1 || return 0
  sources="$(gh_extension_sources)" || return 1
  [[ -n "$sources" ]] || return 0
  confirm "Update managed GitHub CLI extensions?" n || return 0
  while IFS= read -r -u 3 source; do
    [[ -n "$source" ]] || continue
    sfw gh extension upgrade "${source##*/}" || {
      print_error "Failed to update GitHub CLI extension: $source"
      return 1
    }
  done 3<<<"$sources"
  print_success "GitHub CLI extensions updated"
}

component_gh_update() {
  component_gh_install || return 1
  gh_update_extensions
}

component_gh_check() {
  local missing config_dir failed=0

  if ! command_exists gh; then
    print_error "GitHub CLI is missing; run 'dot init'"
    return 1
  fi
  # Stow links the preferences at ~/.config/gh/config.yml. gh reads another
  # directory when GH_CONFIG_DIR or XDG_CONFIG_HOME says so, and `dot stow`
  # cannot fix a link there.
  config_dir="${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}"
  if [[ "$config_dir" == "$HOME/.config/gh" ]]; then
    check_link "$config_dir/config.yml" "$GH_PREFERENCES_FILE" "GitHub CLI preferences" || failed=1
  elif [[ -L "$config_dir/config.yml" ]] && same_path "$config_dir/config.yml" "$GH_PREFERENCES_FILE"; then
    print_success "GitHub CLI preferences"
  else
    print_error "GitHub CLI reads its preferences from $(pretty_path "$config_dir"), not the managed ~/.config/gh; check GH_CONFIG_DIR and XDG_CONFIG_HOME"
    failed=1
  fi
  gh_logged_in || return "$failed"
  missing="$(gh_extensions_missing)" || {
    print_error "Could not read installed GitHub CLI extensions"
    return 1
  }
  if [[ -n "$missing" ]]; then
    print_error "GitHub CLI extensions missing: $(paste -sd ' ' - <<<"$missing"); run 'dot init --only gh'"
    failed=1
  else
    print_success "GitHub CLI extensions"
  fi
  return "$failed"
}

component_gh_pending() {
  local status

  command_exists gh || return 0
  status="$(run_with_time_limit 15 gh auth status 2>&1)" && return 0
  # gh also fails when GitHub is unreachable or rejects a saved token.
  [[ "$status" == *"not logged into any"* ]] || {
    printf "see 'gh auth status'\n"
    return 1
  }
  printf 'sign in to GitHub\n'
}

# The install step skipped the extensions without a login, so run it again.
component_gh_finish() {
  gh auth login || return 1
  component_gh_install
}
