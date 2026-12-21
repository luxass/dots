# shellcheck shell=bash
# 1Password app and CLI. apt handles subsequent upgrades. Tests replace this
# prefix to exercise the real file operations under a temporary directory.
onepassword_apt_root() { printf '%s' ''; }

onepassword_apt_installed() {
  [[ "$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null)" == installed ]]
}

onepassword_apt_arch() {
  local arch
  arch="$(dpkg --print-architecture)" || return 1
  case "$arch" in
    amd64) printf '%s\n' "$arch" ;;
    *)
      print_error "1Password desktop has no supported apt repository for $arch"
      return 1
      ;;
  esac
}

onepassword_apt_source_line() {
  printf 'deb [arch=%s signed-by=/usr/share/keyrings/1password-archive-keyring.gpg] https://downloads.1password.com/linux/debian/%s stable main\n' "$1" "$1"
}

# Reuse the vendor's scoped source under any .list name. Refuse ambiguous
# definitions rather than adding a second source or rewriting a local one.
onepassword_apt_source() {
  local dir="$1/etc/apt" expected file lines found='' default="$1/etc/apt/sources.list.d/1password.list"
  expected="$(onepassword_apt_source_line "$2")"
  for file in "$dir/sources.list" "$dir/sources.list.d/"*.list "$dir/sources.list.d/"*.sources; do
    [[ -f "$file" ]] || continue
    lines="$(awk '{sub(/#.*/, ""); $1=$1} NF {print}' "$file")" || return 1
    [[ "$lines" == *downloads.1password.com/linux/debian* ]] || continue
    if [[ -n "$found" || "$lines" != "$expected" || "$file" == *.sources ]]; then
      print_error "Conflicting 1Password apt source: $file. Review it before retrying."
      return 1
    fi
    found="$file"
  done
  if [[ -z "$found" && (-e "$default" || -L "$default") ]]; then
    print_error "Conflicting 1Password apt source: $default. Leaving it unchanged."
    return 1
  fi
  printf '%s\n' "${found:-$default}"
}

# Install only new files. A temporary file beside the target and a hard link
# publish complete content without replacing even a concurrently created file.
onepassword_apt_publish() {
  local file="$1" target="$2" tmp status=0
  if [[ -e "$target" || -L "$target" ]]; then
    if [[ -f "$target" ]] && cmp -s "$file" "$target"; then
      return 0
    fi
    print_error "Conflicting 1Password file: $target. Leaving it unchanged."
    return 1
  fi
  run_as_root mkdir -p "${target%/*}" || return 1
  tmp="$(run_as_root mktemp "$target.XXXXXX")" || return 1
  if ! run_as_root install -m 0644 "$file" "$tmp" || ! run_as_root ln "$tmp" "$target"; then
    print_error "Failed to publish $target"
    status=1
  fi
  run_as_root rm -f "$tmp" || return 1
  return "$status"
}

# Validate the only primary key and pin the vendor's debsig policy before
# publishing anything. Keep gpg's temporary keyring out of the user's HOME.
onepassword_apt_prepare() {
  local work="$1" records fingerprints digest
  local fetch=(curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 30)
  "${fetch[@]}" -o "$work/key.asc" "$ONEPASSWORD_KEY_URL" || return 1
  records="$(gpg --homedir "$work" --batch --with-colons --show-keys "$work/key.asc")" || return 1
  fingerprints="$(awk -F: '$1 == "pub" {want=1} want && $1 == "fpr" {print $10; want=0}' <<<"$records")"
  if [[ "$fingerprints" != "$ONEPASSWORD_SIGNING_KEY" ]]; then
    print_error "Unexpected 1Password signing key fingerprint. Expected $ONEPASSWORD_SIGNING_KEY"
    return 1
  fi
  gpg --homedir "$work" --batch --dearmor --output "$work/key.gpg" "$work/key.asc" || return 1
  "${fetch[@]}" -o "$work/1password.pol" https://downloads.1password.com/linux/debian/debsig/1password.pol || return 1
  digest="$(sha256_digest "$work/1password.pol")" || return 1
  if [[ "${digest%% *}" != c0c148807d8dc588750a9cc512c7243ed10a9cfd5519a5a6f0a038ad66a19c39 ]]; then
    print_error 'Unexpected 1Password debsig policy checksum'
    return 1
  fi
}

onepassword_apt_setup() {
  local root="$1" work="$2" arch source_file id="${ONEPASSWORD_SIGNING_KEY: -16}"
  shift 2
  arch="$(onepassword_apt_arch)" || return 1
  source_file="$(onepassword_apt_source "$root" "$arch")" || return 1
  onepassword_apt_prepare "$work" || {
    print_error 'Could not download and validate the 1Password apt signing material'
    return 1
  }
  onepassword_apt_publish "$work/key.gpg" "$root/usr/share/keyrings/1password-archive-keyring.gpg" || return 1
  onepassword_apt_publish "$work/key.gpg" "$root/usr/share/debsig/keyrings/$id/debsig.gpg" || return 1
  onepassword_apt_publish "$work/1password.pol" "$root/etc/debsig/policies/$id/1password.pol" || return 1
  if [[ ! -f "$source_file" ]]; then
    onepassword_apt_source_line "$arch" >"$work/1password.list" || return 1
    onepassword_apt_publish "$work/1password.list" "$source_file" || return 1
  fi

  # Limit this transaction to the vendor source without deleting other indexes.
  local options=(-o "Dir::Etc::sourcelist=$source_file" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=false)
  if ! apt_get update "${options[@]}" -o APT::Update::Error-Mode=any; then
    print_error "Failed to refresh $source_file. Retry with 'dot init --only onepassword'."
    return 1
  fi
  # Fetch exact archives from the scoped signed index. Ubuntu sources
  # must be enabled for the app's GTK and other dependencies at install time.
  if ! (cd "$work" && apt_get download "${options[@]}" "$@"); then
    print_error "Failed to download $* from $source_file. Retry with 'dot init --only onepassword'."
    return 1
  fi
  local archives=("$work"/*.deb)
  if [[ "${#archives[@]}" -ne "$#" || ! -f "${archives[0]}" ]] || ! apt_get install -y --no-remove "${archives[@]}"; then
    print_error "Failed to install $*. Retry with 'dot init --only onepassword'."
    return 1
  fi
}

onepassword_apt_check() {
  local root arch source_file version
  root="$(onepassword_apt_root)" || return 1
  local name
  while read -r name; do
    if ! onepassword_apt_installed "$name"; then
      print_warning "$name is missing. Run 'dot init --only onepassword'."
      return 1
    fi
  done < <(onepassword_packages)
  if ! same_path "$(command -v op)" "$root/usr/bin/op"; then
    print_warning "The apt 1Password CLI is missing from PATH or shadowed by another op. Expected $root/usr/bin/op."
    return 1
  fi
  if ! version="$(op --version)" || [[ -z "$version" ]]; then
    print_warning '1Password CLI failed to report its version'
    return 1
  fi
  print_success "1Password CLI $version"
  arch="$(onepassword_apt_arch)" || return 1
  source_file="$(onepassword_apt_source "$root" "$arch")" || return 1
  if [[ ! -r "$root/usr/share/keyrings/1password-archive-keyring.gpg" || ! -r "$source_file" ]]; then
    print_warning 'The 1Password apt source or signing key is missing. Review how to update the installed CLI.'
  else
    print_info 'apt manages 1Password CLI upgrades'
  fi
}

onepassword_apt_install() {
  local root work status=0 name missing=()
  root="$(onepassword_apt_root)" || return 1
  while read -r name; do
    onepassword_apt_installed "$name" && continue
    if [[ "$name" == 1password-cli ]] && { command_exists op || [[ -e "$root/usr/bin/op" || -L "$root/usr/bin/op" ]]; }; then
      print_error 'An unmanaged op already exists. Resolve the conflict before installing 1password-cli.'
      return 1
    fi
    missing+=("$name")
  done < <(onepassword_packages)
  if [[ "${#missing[@]}" -eq 0 ]]; then
    onepassword_apt_check
    return
  fi
  root_allowed "Installing ${missing[*]}" || return 1
  if ! command_exists gpg || ! command_exists curl; then
    print_error "1Password setup needs gpg and curl. Run 'dot init --only packages' first."
    return 1
  fi
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-1password-apt.XXXXXX")" || return 1
  onepassword_apt_setup "$root" "$work" "${missing[@]}" || status=1
  rm -rf "$work"
  [[ "$status" -eq 0 ]] || return 1
  hash -r
  onepassword_apt_check
}
