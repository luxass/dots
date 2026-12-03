# shellcheck shell=bash
# Repository hooks, the public Git configuration, and its checks. doctor also
# runs the secret scan (dot/lib/secret-scan.sh) here.
define_component git required "Git configuration and repository hooks"

# Agent picker history is local preference, not skill provenance. Match the
# native lock's missing final newline; leave the on-disk lock untouched.
readonly GIT_SKILLS_LOCK_CLEAN="jq -j 'del(.lastSelectedAgents)'"

# The tracked Git configuration. Stow links the public file into HOME.
readonly GIT_CONFIG_DIR="$STOW_DIR/git/.config/git"
readonly GIT_PUBLIC_CONFIG="$GIT_CONFIG_DIR/config"
# The public configuration includes platform.conf before local.conf. It links to
# the tracked linux.conf on Linux and macos.conf on macOS.
readonly GIT_PLATFORM_CONFIG="$HOME/.config/git/platform.conf"

# git_platform_config_name: print the tracked file platform.conf links to on
# this OS, or fail on an OS without one.
git_platform_config_name() {
  if is_linux; then
    printf 'linux.conf\n'
  elif is_macos; then
    printf 'macos.conf\n'
  else
    return 1
  fi
}

# git_link_platform_config: a relative link, beside the Stow link to the public file.
git_link_platform_config() {
  local name

  name="$(git_platform_config_name)" || return 0
  ensure_link "$GIT_PLATFORM_CONFIG" "$name"
}

# Private starters are created once. Existing local customization is never replaced.
git_create_private_starters() {
  local dir="$HOME/.config/git"
  (
    umask 077
    mkdir -p "$dir/extras" || return 1
    if [[ ! -e "$dir/local.conf" && ! -L "$dir/local.conf" ]]; then
      cat >"$dir/local.conf" <<'GIT_LOCAL' || return 1
# Private machine customization. Personal defaults remain in the managed config.
# Add includes and overrides here. The examples below are deliberately inactive.

# Work repositories under one folder:
# [includeIf "gitdir:~/work/"]
#     path = extras/work.conf

# Work repositories selected by remote URL (use your own organization):
# [includeIf "hasconfig:remote.*.url:git@github.com:YOUR_ORG/**"]
#     path = extras/work.conf
# [includeIf "hasconfig:remote.*.url:https://github.com/YOUR_ORG/**"]
#     path = extras/work.conf
GIT_LOCAL
      print_success "Created $(pretty_path "$dir/local.conf")"
    fi
    if [[ ! -e "$dir/extras/work.conf" && ! -L "$dir/extras/work.conf" ]]; then
      cat >"$dir/extras/work.conf" <<'GIT_WORK' || return 1
# Private work identity. Fill in all identity fields together before enabling it.
# Keep private keys in your SSH agent or 1Password, never in this file.

# [user]
#     name = YOUR_WORK_NAME
#     email = YOUR_WORK_EMAIL
#     signingkey = YOUR_WORK_PUBLIC_SIGNING_KEY
GIT_WORK
      print_success "Created $(pretty_path "$dir/extras/work.conf")"
    fi
  )
}

git_install_hooks() {
  repo_is_git || {
    print_error "$DOTFILES_DIR is not a Git repository"
    return 1
  }
  repo_git config core.hooksPath .githooks || return 1
  print_success "Git hooks path set to .githooks"
  # Pi settings are no longer tracked; drop the filter older versions configured.
  repo_git config --unset-all filter.pi-settings.clean >/dev/null 2>&1 || true
  repo_git config filter.skills-lock.clean "$GIT_SKILLS_LOCK_CLEAN" || return 1
  print_success "Skills lock filter configured"
}

git_check_hooks() {
  if [[ "$(repo_git config --get core.hooksPath || true)" == .githooks ]]; then
    print_success "Git hooks path"
  else
    print_warning "Git hooks path is not .githooks; run 'dot hooks'"
  fi
  if [[ "$(repo_git config --get filter.skills-lock.clean || true)" == "$GIT_SKILLS_LOCK_CLEAN" ]]; then
    print_success "Skills lock filter"
  else
    print_warning "Skills lock filter is not configured; run 'dot hooks'"
  fi
  if [[ ! -x "$DOTFILES_DIR/.githooks/pre-push" ]]; then
    print_error "pre-push hook is not executable"
    return 1
  fi
}

# git_check_identity: the public configuration is linked and names an
# identity, and the effective configuration (with local includes) has one too.
# A signing key is optional in the public file.
git_check_identity() {
  local field expected actual failed=0

  check_link "$HOME/.config/git/config" "$GIT_PUBLIC_CONFIG" "Git configuration link" || failed=1
  for field in user.name user.email user.signingkey; do
    expected="$(git config --no-includes --file "$GIT_PUBLIC_CONFIG" --get "$field" || true)"
    actual="$(git config --global --includes --get "$field" || true)"
    if [[ -z "$expected" && "$field" != user.signingkey ]]; then
      print_error "Missing public Git $field; edit stow/git/.config/git/config"
      failed=1
    else
      print_success "Public Git default $field"
    fi
    if [[ -z "$actual" && ("$field" != user.signingkey || -n "$expected") ]]; then
      print_error "Effective Git $field is missing; check your local includes"
      failed=1
    fi
  done
  return "$failed"
}

# git_check_ca_bundle: Git uses the CA bundle the tracked configuration names:
# Homebrew's on macOS (the public file) and the system's on Linux (linux.conf).
git_check_ca_bundle() {
  local bundle configured bundle_file="$GIT_PUBLIC_CONFIG" bundle_label=Homebrew

  if is_linux; then
    bundle_file="$GIT_CONFIG_DIR/linux.conf"
    bundle_label=system
  fi
  bundle="$(git config --file "$bundle_file" --path --get http.sslCAInfo)" || {
    print_error "No http.sslCAInfo in $(pretty_path "$bundle_file")"
    return 1
  }
  configured="$(git config --global --includes --path --get http.sslCAInfo || true)"
  if [[ "$configured" == "$bundle" && -s "$bundle" && -r "$bundle" ]]; then
    print_success "Git $bundle_label CA bundle"
  else
    print_error "Git CA bundle is missing or overridden; check $bundle_label ca-certificates and ~/.config/git/config"
    return 1
  fi
}

component_git_install() {
  git_create_private_starters || return 1
  git_link_platform_config || return 1
  git_install_hooks
}

component_git_check() {
  local platform_config failed=0

  git_check_hooks || failed=1
  git_check_identity || failed=1
  if platform_config="$(git_platform_config_name)"; then
    check_link "$GIT_PLATFORM_CONFIG" "$GIT_CONFIG_DIR/$platform_config" \
      "Git platform overrides ($platform_config)" "dot init --only git" || failed=1
  fi
  git_check_ca_bundle || failed=1
  report_secret_scan || failed=1
  return "$failed"
}
