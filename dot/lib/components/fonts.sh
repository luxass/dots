# shellcheck shell=bash
# Install font files the user supplies outside the public dotfiles.
define_component fonts optional "Local fonts"

readonly DOT_FONTS_REPO="git@github.com:luxass/fonts.git"
readonly DOT_FONTS_SOURCE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dot/fonts"
fonts_install_dir() {
  if is_linux; then
    printf '%s/fonts\n' "${XDG_DATA_HOME:-$HOME/.local/share}"
  else
    printf '%s/Library/Fonts\n' "$HOME"
  fi
}

DOT_RELAY_MONO_FACES=("$DOT_FONTS_SOURCE_DIR"/dist/RelayMono-{Regular,Bold,Italic,BoldItalic}.ttf)
readonly DOT_RELAY_MONO_FACES

# A local folder with only user-supplied fonts does not need a Relay Mono set.
fonts_check_relay_mono_dist() {
  local face
  [[ -e "$DOT_FONTS_SOURCE_DIR/.git" || -e "$DOT_FONTS_SOURCE_DIR/dist" ]] || return 0

  for face in "${DOT_RELAY_MONO_FACES[@]}"; do
    if [[ ! -f "$face" || ! -s "$face" || -L "$face" ]]; then
      print_warning "Missing or invalid prebuilt font dist/${face##*/}. Restore it in the local font repository."
      return 1
    fi
  done
}

# Install one font from a complete copy. Without REPLACE=true, an existing file stays.
# With it, a different file is backed up and replaced, so dot can update the fonts it owns.
fonts_install_file() {
  local source="$1" destination="$2" replace="${3:-false}" temporary status=0

  if [[ -e "$destination" || -L "$destination" ]]; then
    [[ "$replace" == true ]] || return 0
    [[ -f "$destination" && ! -L "$destination" ]] || return 0
    ! cmp -s "$source" "$destination" || return 0
  fi
  temporary="$(mktemp "${destination%/*}/.dot-font.XXXXXX")" || return 1
  if ! install -m 0644 "$source" "$temporary"; then
    rm -f "$temporary"
    return 1
  fi
  if [[ -e "$destination" ]]; then
    if ! backup_path "$destination" || ! mv -f "$temporary" "$destination"; then
      rm -f "$temporary"
      return 1
    fi
    print_success "Updated font ${destination##*/}"
    DOT_FONTS_REPLACED=true
    return 0
  fi
  if ln -n "$temporary" "$destination"; then
    DOT_FONTS_CHANGED=true
  else
    status=1
  fi
  rm -f "$temporary" || return 1
  return "$status"
}

# Pull the font repository before an update. Local changes or a failed pull leave the
# checkout as it is, and the install continues with the files already there.
fonts_pull_source() {
  local changes

  [[ -e "$DOT_FONTS_SOURCE_DIR/.git" ]] || return 0
  if ! changes="$(git -C "$DOT_FONTS_SOURCE_DIR" status --porcelain)"; then
    print_warning "Could not read the font repository in $(pretty_path "$DOT_FONTS_SOURCE_DIR"). Installing its current files."
    return 0
  fi
  if [[ -n "$changes" ]]; then
    print_warning "The font repository in $(pretty_path "$DOT_FONTS_SOURCE_DIR") has local changes. Skipping git pull."
    return 0
  fi
  if ! git -C "$DOT_FONTS_SOURCE_DIR" pull --ff-only --quiet; then
    print_warning "Could not pull the font repository. Installing its current files."
  fi
}

component_fonts_install() {
  local source

  if [[ ! -e "$DOT_FONTS_SOURCE_DIR" && ! -L "$DOT_FONTS_SOURCE_DIR" ]] && confirm "Clone the private font repository over SSH?" n; then
    mkdir -p "$(dirname "$DOT_FONTS_SOURCE_DIR")" || return 1
    if ! git clone --depth 1 -- "$DOT_FONTS_REPO" "$DOT_FONTS_SOURCE_DIR"; then
      print_error "Could not clone the private font repository. Make sure your GitHub SSH key has access."
      return 1
    fi
  fi

  fonts_check_relay_mono_dist || return 1

  DOT_FONTS_CHANGED=false
  DOT_FONTS_REPLACED=false
  # Dot owns the Relay Mono faces and replaces them when the checkout changes.
  # It never replaces other installed fonts.
  for source in "${DOT_RELAY_MONO_FACES[@]}"; do
    fonts_install_source "$source" true || return 1
  done
  for source in "$DOT_FONTS_SOURCE_DIR"/*.otf "$DOT_FONTS_SOURCE_DIR"/*.ttf; do
    fonts_install_source "$source" false || return 1
  done
  if is_linux && [[ "$DOT_FONTS_CHANGED" == true || "$DOT_FONTS_REPLACED" == true ]] && command_exists fc-cache; then
    fc-cache -f "$(fonts_install_dir)" || return 1
  fi
  if [[ "$DOT_FONTS_REPLACED" == true ]]; then
    print_info "Relaunch Rex and other apps that use Relay Mono to load the updated fonts."
  fi
  component_fonts_check
}

# Install one regular, non-empty font file from the source folder.
fonts_install_source() {
  local source="$1" replace="$2"

  [[ -f "$source" && -s "$source" && ! -L "$source" ]] || return 0
  local dir
  dir="$(fonts_install_dir)" || return 1
  mkdir -p "$dir" || return 1
  if ! fonts_install_file "$source" "$dir/${source##*/}" "$replace"; then
    print_error "Could not install font ${source##*/}"
    return 1
  fi
}

component_fonts_update() {
  fonts_pull_source
  component_fonts_install
}

component_fonts_check() {
  local source destination found=false incomplete=false

  fonts_check_relay_mono_dist || return 1

  for source in "${DOT_RELAY_MONO_FACES[@]}" "$DOT_FONTS_SOURCE_DIR"/*.otf "$DOT_FONTS_SOURCE_DIR"/*.ttf; do
    [[ -f "$source" && -s "$source" && ! -L "$source" ]] || continue
    found=true
    destination="$(fonts_install_dir)/${source##*/}"
    if [[ ! -f "$destination" || ! -s "$destination" ]]; then
      print_warning "Missing font ${source##*/}. Run dot init --only fonts."
      incomplete=true
    elif [[ "$source" == "$DOT_FONTS_SOURCE_DIR/dist/"* ]] && ! cmp -s "$source" "$destination"; then
      print_warning "Outdated font ${source##*/}. Run dot update --only fonts."
      incomplete=true
    fi
  done
  [[ "$incomplete" == false ]] || return 1
  if [[ "$found" == false ]]; then
    print_info "No local font files in $(pretty_path "$DOT_FONTS_SOURCE_DIR")"
  else
    print_success "All supplied fonts are installed"
  fi
}
