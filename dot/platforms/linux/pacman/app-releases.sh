# shellcheck shell=bash
# Verified, pinned upstream artifacts for tools Arch does not package. Keep
# each URL and SHA-256 together so an update can be reviewed as one change.
readonly ARCH_APPS_BIN_DIR="$HOME/.local/bin"
readonly ARCH_APPS_RELEASE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dot/arch-apps"

# Extract the verified AppImage once. Run its bundled launcher without a FUSE
# mount or a writable AppImage for the app's self-updater to replace.
arch_apps_unpack_appimage() {
  local archive="$1" payload="$2" launcher="$3"

  chmod 0755 "$archive" || return 1
  (cd "$payload" && "$archive" --appimage-extract >/dev/null) || return 1
  [[ -x "$payload/squashfs-root/AppRun" ]] || return 1
  cat >"$payload/$launcher" <<'LAUNCHER' || return 1
#!/bin/sh
launcher=$(readlink -f -- "$0") || exit 1
export APPDIR="${launcher%/*}/squashfs-root"
unset APPIMAGE
exec "$APPDIR/AppRun" "$@"
LAUNCHER
  chmod 0755 "$payload/$launcher" || return 1
}

arch_apps_unpack_release() {
  local format="$1" archive="$2" payload="$3" entry="$4"
  case "$format" in
    tar.gz) tar -xzf "$archive" -C "$payload" ;;
    zip) unzip -q "$archive" -d "$payload" ;;
    appimage) arch_apps_unpack_appimage "$archive" "$payload" "$entry" ;;
    raw) install -m 0755 "$archive" "$payload/$entry" ;;
    font) install -m 0644 "$archive" "$payload/$entry" ;;
  esac
}

arch_apps_stage_release() (
  local name="$1" url="$2" digest="$3" format="$4" entry="$5" destination="$6" work actual

  mkdir -p "${destination%/*}" || return 1
  work="$(mktemp -d "${destination%/*}/.download.XXXXXX")" || return 1
  trap 'rm -rf "$work"' EXIT
  mkdir "$work/payload" || return 1
  if ! curl --proto '=https' --tlsv1.2 -fsSL --retry 2 -o "$work/asset" "$url"; then
    print_error "Could not download the first-party $name release"
    return 1
  fi
  if ! actual="$(sha256_digest "$work/asset")" || [[ "${actual%% *}" != "$digest" ]]; then
    print_error "The first-party $name release did not match its SHA-256"
    return 1
  fi
  if ! arch_apps_unpack_release "$format" "$work/asset" "$work/payload" "$entry" \
    || [[ ! -f "$work/payload/$entry" || ("$format" != font && ! -x "$work/payload/$entry") ]]; then
    print_error "The first-party $name release did not contain $entry"
    return 1
  fi
  mv "$work/payload" "$destination" || return 1
)

# arch_apps_release PHASE NAME VERSION URL SHA256 FORMAT ENTRY: maintain a
# user-local link to one immutable release. Never take over another install.
arch_apps_release() {
  local phase="$1" name="$2" version="$3" url="$4" digest="$5" format="$6" entry="$7"
  local target current destination

  destination="$ARCH_APPS_RELEASE_DIR/$name/$version"
  if [[ "$format" == font ]]; then
    target="$(fonts_install_dir)/$name"
  else
    target="$ARCH_APPS_BIN_DIR/$name"
  fi
  current="$(readlink "$target" 2>/dev/null || true)"
  if [[ "$current" == "$destination/$entry" && -f "$target" ]]; then
    print_success "$name $version"
    return 0
  fi
  if [[ "$current" != "$ARCH_APPS_RELEASE_DIR/$name/"* ]] \
    && { [[ -e "$target" || -L "$target" ]] || { [[ "$format" != font ]] && command_exists "$name"; }; }; then
    print_info "Leaving the existing $name installation alone"
    return 0
  fi
  if [[ "$phase" == check ]]; then
    print_warning "$name $version is not installed; run 'dot init --only arch_apps'"
    return 1
  fi
  if [[ ! -f "$destination/$entry" ]]; then
    print_info "Installing $name $version from its publisher"
    arch_apps_stage_release "$name" "$url" "$digest" "$format" "$entry" "$destination" || return 1
  fi
  ensure_link "$target" "$destination/$entry" || return 1
}

arch_apps_cli_releases() {
  local phase="$1" failed=0

  arch_apps_release "$phase" actioneer 0.2.0 \
    https://github.com/luxass/actioneer/releases/download/v0.2.0/actioneer-0.2.0-x86_64-unknown-linux-gnu.tar.gz \
    1f2e8baf480748ebdd116aff2726862f302d9d290694fd527b8c5ccf495218c7 tar.gz \
    actioneer-0.2.0-x86_64-unknown-linux-gnu/actioneer || failed=1
  arch_apps_release "$phase" agent-repos 0.0.5 \
    https://github.com/luxass/agent-repos/releases/download/v0.0.5/agent-repos-0.0.5-x86_64-unknown-linux-musl.tar.gz \
    2730bcd7b087f2a8c0b5a8cd6ec181896d4f8719cfcc552f4d35fb0dde1b7a7f tar.gz \
    agent-repos-0.0.5-x86_64-unknown-linux-musl/agent-repos || failed=1
  arch_apps_release "$phase" git-credential-manager 3.0.2 \
    https://github.com/git-ecosystem/git-credential-manager/releases/download/v3.0.2/gcm-linux-x64-3.0.2.tar.gz \
    b8e59e22a830006ca4d93e34513effbb2d9fc0c45d9ccf40395eaab7c4c1b97e tar.gz git-credential-manager || failed=1
  arch_apps_release "$phase" swiftlint 0.65.1 \
    https://github.com/realm/SwiftLint/releases/download/0.65.1/swiftlint_linux_amd64.zip \
    caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d zip swiftlint-static || failed=1

  return "$failed"
}

arch_apps_font_releases() {
  local phase="$1" failed=0

  arch_apps_release "$phase" Monocraft.ttc 4.2.1 \
    https://github.com/IdreesInc/Monocraft/releases/download/v4.2.1/Monocraft.ttc \
    0ea1aea12f03d552a469fc017f19ea927b53bf9d21e60a41c5c476c3faf3c7f9 font Monocraft.ttc || failed=1
  arch_apps_release "$phase" Monocraft-nerd-fonts-patched.ttc 4.2.1 \
    https://github.com/IdreesInc/Monocraft/releases/download/v4.2.1/Monocraft-nerd-fonts-patched.ttc \
    67f88ff9e7c6560f6cf60fb062fd353a72f62dc2654462950c65b63ed53d9754 font Monocraft-nerd-fonts-patched.ttc || failed=1

  return "$failed"
}
