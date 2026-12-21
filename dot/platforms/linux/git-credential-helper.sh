# shellcheck shell=bash
# The git-credential-github-app release to install. It has no installer script, so
# linux_extras_install_credential_helper downloads the archive and checks it against
# the release's SHA256SUMS. Devboxes use it as GitHub's credential helper (git.md).
# renovate: datasource=github-releases depName=luxass/git-credential-github-app
readonly GIT_CREDENTIAL_GITHUB_APP_VERSION="v0.1.0"

# linux_extras_credential_helper_version: the installed helper's version, or nothing.
linux_extras_credential_helper_version() {
  [[ -x "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app" ]] || return 0
  "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app" version 2>/dev/null || true
}

# linux_extras_install_credential_helper: install the pinned release unless it is already there.
linux_extras_install_credential_helper() {
  local version="$GIT_CREDENTIAL_GITHUB_APP_VERSION" arch archive base work status=0

  if [[ "$(linux_extras_credential_helper_version)" == "$version" ]]; then
    print_success "git-credential-github-app $version"
    return 0
  fi
  case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64 | arm64) arch=arm64 ;;
    *)
      print_error "git-credential-github-app has no release for $(uname -m)"
      return 1
      ;;
  esac
  archive="git-credential-github-app_${version}_linux_${arch}.tar.gz"
  base="https://github.com/luxass/git-credential-github-app/releases/download/$version"
  print_info "Installing git-credential-github-app $version into $(pretty_path "$LINUX_EXTRAS_BIN_DIR")"

  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-linux-extras.XXXXXX")" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/$archive" "$base/$archive" \
    || ! curl --proto '=https' --tlsv1.2 -fsSL -o "$work/SHA256SUMS" "$base/SHA256SUMS"; then
    print_error "Failed to download git-credential-github-app $version"
    status=1
  elif ! (cd "$work" && grep -F "  ./$archive" SHA256SUMS | sha256sum --check --status); then
    print_error "git-credential-github-app $version does not match its SHA256SUMS"
    status=1
  elif ! tar -xzf "$work/$archive" -C "$work" \
    || ! install -m 0755 "$work/git-credential-github-app" "$LINUX_EXTRAS_BIN_DIR/git-credential-github-app"; then
    print_error "Failed to install git-credential-github-app $version"
    status=1
  else
    print_success "git-credential-github-app $version installed"
  fi
  rm -rf "$work"
  return "$status"
}
