# shellcheck shell=bash
# 1Password on Arch Linux: the op CLI everywhere, and the app on machines that
# have a desktop. Arch's repositories lack both, so dot builds pacman
# packages with makepkg as the user and installs them with pacman -U as root:
#   1password      1Password's own AUR package, after checking that 1Password
#                  maintains it and that every source is from 1Password's server
#   1password-cli  dot's PKGBUILD in packages/pkgbuild (the AUR's is not 1Password's)
# Homebrew installs both on macOS (packages/bundle).
define_component onepassword optional "1Password (CLI, and the app on desktops)" linux

# 1Password's signing key for the app tarball and op.
readonly ONEPASSWORD_SIGNING_KEY="3FEF9748469ADBE15DA7CA80AC2D62742012EA22"
readonly ONEPASSWORD_KEY_URL="https://downloads.1password.com/linux/keys/1password.asc"
readonly ONEPASSWORD_AUR_URL="https://aur.archlinux.org"
readonly ONEPASSWORD_CLI_PKGBUILD_DIR="$PACKAGES_DIR/pkgbuild/1password-cli"
readonly ONEPASSWORD_DISPLAY_MANAGER_UNIT="${DOT_DISPLAY_MANAGER_UNIT:-/etc/systemd/system/display-manager.service}"

# onepassword_is_desktop: a display manager (such as plasmalogin or sddm) is
# enabled, which links display-manager.service. Unlike DISPLAY, this also holds
# over SSH. Arch's default target is graphical.target even without a desktop.
onepassword_is_desktop() {
  [[ -e "$ONEPASSWORD_DISPLAY_MANAGER_UNIT" ]]
}

# onepassword_packages: the packages this machine gets, one per line.
onepassword_packages() {
  printf '1password-cli\n'
  if onepassword_is_desktop; then
    printf '1password\n'
  fi
}

# onepassword_installed_version NAME: pacman's version of NAME, or nothing.
onepassword_installed_version() {
  pacman -Q "$1" 2>/dev/null | awk '{ print $2 }'
}

# onepassword_aur_info: the AUR's JSON for the 1password package.
onepassword_aur_info() {
  curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 30 \
    "$ONEPASSWORD_AUR_URL/rpc/v5/info?arg%5B%5D=1password"
}

# onepassword_wanted_version NAME: the version dot builds, as pkgver-pkgrel.
# For the app, the AUR's current version, but only while 1Password maintains it.
onepassword_wanted_version() {
  local info maintainer

  if [[ "$1" == 1password-cli ]]; then
    awk -F= '$1 == "pkgver" { v = $2 } $1 == "pkgrel" { r = $2 } END { if (v && r) print v "-" r; else exit 1 }' \
      "$ONEPASSWORD_CLI_PKGBUILD_DIR/PKGBUILD"
    return
  fi

  info="$(onepassword_aur_info)" || {
    print_error "Could not read the 1password package from the AUR"
    return 1
  }
  maintainer="$(jq -r '.results[0].Maintainer // empty' <<<"$info")"
  if [[ "$maintainer" != 1Password ]]; then
    print_error "The AUR's 1password package is maintained by '${maintainer:-nobody}', not 1Password; not building it"
    return 1
  fi
  jq -r '.results[0].Version // empty' <<<"$info"
}

# onepassword_is_current NAME WANTED: NAME is installed at WANTED or newer.
onepassword_is_current() {
  local installed

  installed="$(onepassword_installed_version "$1")"
  [[ -n "$installed" ]] && [[ "$(vercmp "$installed" "$2")" -ge 0 ]]
}

# onepassword_check_srcinfo DIR: the AUR checkout's .SRCINFO downloads only
# from 1Password's server and accepts only 1Password's signing key. .SRCINFO
# is read as text; nothing from the AUR runs before this passes.
onepassword_check_srcinfo() {
  local srcinfo="$1/.SRCINFO" keys sources bad_sources

  [[ -f "$srcinfo" ]] || {
    print_error "The AUR's 1password checkout has no .SRCINFO"
    return 1
  }
  keys="$(awk -F' = ' '$1 ~ /^[[:space:]]*validpgpkeys$/ { print $2 }' "$srcinfo" | sort -u)"
  sources="$(awk -F' = ' '$1 ~ /^[[:space:]]*source(_[a-z0-9_]+)?$/ { print $2 }' "$srcinfo")"
  bad_sources="$(grep -v '^https://downloads\.1password\.com/' <<<"$sources" || true)"
  if [[ "$keys" != "$ONEPASSWORD_SIGNING_KEY" ]]; then
    print_error "The AUR's 1password package does not accept only 1Password's signing key; not building it"
    return 1
  fi
  if [[ -z "$sources" || -n "$bad_sources" ]]; then
    print_error "The AUR's 1password package downloads from outside downloads.1password.com; not building it"
    return 1
  fi
}

# onepassword_import_key: put 1Password's signing key in the user's GnuPG
# keyring, where makepkg checks signatures. Imports only a download whose one
# key has the pinned fingerprint.
onepassword_import_key() {
  local work fingerprints status=1

  gpg --list-keys "$ONEPASSWORD_SIGNING_KEY" >/dev/null 2>&1 && return 0
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-1password-key.XXXXXX")" || return 1
  print_info "Importing 1Password's signing key"
  if ! curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 30 \
    -o "$work/key.asc" "$ONEPASSWORD_KEY_URL"; then
    print_error "Failed to download 1Password's signing key"
  elif ! fingerprints="$(gpg --with-colons --import-options show-only --import "$work/key.asc" 2>/dev/null \
    | awk -F: '$1 == "pub" { want = 1; next } want && $1 == "fpr" { print $10; want = 0 }')"; then
    print_error "Could not read 1Password's signing key"
  elif [[ "$fingerprints" != "$ONEPASSWORD_SIGNING_KEY" ]]; then
    print_error "The downloaded key is not 1Password's ($ONEPASSWORD_SIGNING_KEY); not importing it"
  elif ! gpg --import "$work/key.asc" 2>/dev/null; then
    print_error "Failed to import 1Password's signing key"
  else
    status=0
  fi
  rm -rf "$work"
  return "$status"
}

# onepassword_build NAME DEST: build NAME into DEST as the current user and
# print the package file. --nodeps: pacman -U installs the runtime
# dependencies from the repositories, so the build needs no root.
onepassword_build() {
  local name="$1" dest="$2" source_dir="$2/$1" package_file

  if [[ "$name" == 1password-cli ]]; then
    cp -R "$ONEPASSWORD_CLI_PKGBUILD_DIR" "$source_dir" || return 1
  else
    git clone --quiet --depth 1 "$ONEPASSWORD_AUR_URL/1password.git" "$source_dir" || {
      print_error "Failed to clone the AUR's 1password package"
      return 1
    }
    onepassword_check_srcinfo "$source_dir" || return 1
  fi

  print_info "Building $name with makepkg" >&2
  if ! (cd "$source_dir" && PKGDEST="$dest" makepkg --nodeps --noconfirm --cleanbuild >&2); then
    print_error "makepkg failed for $name"
    return 1
  fi
  package_file="$(cd "$source_dir" && PKGDEST="$dest" makepkg --packagelist | grep -v -- '-debug-' | head -n 1)"
  [[ -f "$package_file" ]] || {
    print_error "makepkg built $name, but the package file is missing"
    return 1
  }
  printf '%s\n' "$package_file"
}

# onepassword_build_outdated DEST: build every wanted package that is missing
# or older than the wanted version, and print the package files. Installs
# nothing and needs no root.
onepassword_build_outdated() {
  local dest="$1" name wanted

  onepassword_import_key >&2 || return 1
  while IFS= read -r name; do
    wanted="$(onepassword_wanted_version "$name")" || return 1
    if onepassword_is_current "$name" "$wanted"; then
      print_success "$name $(onepassword_installed_version "$name")" >&2
      continue
    fi
    onepassword_build "$name" "$dest" || return 1
  done < <(onepassword_packages)
}

# onepassword_install: build what is missing or outdated, then install it.
onepassword_install() {
  local dest package_files status=0

  if [[ "$DOT_PACKAGE_MANAGER" != pacman ]]; then
    print_verbose "dot installs 1Password on Linux only on Arch Linux"
    return 0
  fi
  dest="$(mktemp -d "${TMPDIR:-/tmp}/dot-1password.XXXXXX")" || return 1
  if ! package_files="$(onepassword_build_outdated "$dest")"; then
    status=1
  elif [[ -n "$package_files" ]]; then
    # shellcheck disable=SC2086 # package file paths have no spaces
    pacman_as_root -U --noconfirm $package_files || status=1
  fi
  rm -rf "$dest"
  [[ "$status" -eq 0 ]] || return 1
  [[ -z "$package_files" ]] || print_success "1Password is installed"
}

component_onepassword_install() {
  onepassword_install
}

component_onepassword_update() {
  onepassword_install
}

component_onepassword_check() {
  local name failed=0

  [[ "$DOT_PACKAGE_MANAGER" == pacman ]] || return 0
  while IFS= read -r name; do
    if [[ -n "$(onepassword_installed_version "$name")" ]]; then
      print_success "$name $(onepassword_installed_version "$name")"
    else
      print_warning "$name is missing; run 'dot init --only onepassword'"
      failed=1
    fi
  done < <(onepassword_packages)
  return "$failed"
}
