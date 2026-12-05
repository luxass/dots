# shellcheck shell=bash
# Install font files the user supplies outside the public dotfiles.
define_component fonts optional "Local fonts" darwin

readonly DOT_FONTS_REPO="git@github.com:luxass/fonts.git"
readonly DOT_FONTS_SOURCE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dot/fonts"
readonly DOT_FONTS_INSTALL_DIR="$HOME/Library/Fonts"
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

# Install one font from a complete copy without overwriting an existing file.
fonts_install_file() {
  local source="$1" destination="$2" temporary status=0

  [[ ! -e "$destination" && ! -L "$destination" ]] || return 0
  temporary="$(mktemp "$DOT_FONTS_INSTALL_DIR/.dot-font.XXXXXX")" || return 1
  if ! install -m 0644 "$source" "$temporary" || ! ln -n "$temporary" "$destination"; then
    status=1
  fi
  rm -f "$temporary" || return 1
  return "$status"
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

  for source in "${DOT_RELAY_MONO_FACES[@]}" "$DOT_FONTS_SOURCE_DIR"/*.otf "$DOT_FONTS_SOURCE_DIR"/*.ttf; do
    [[ -f "$source" && -s "$source" && ! -L "$source" ]] || continue
    mkdir -p "$DOT_FONTS_INSTALL_DIR" || return 1
    if ! fonts_install_file "$source" "$DOT_FONTS_INSTALL_DIR/${source##*/}"; then
      print_error "Could not install font ${source##*/}"
      return 1
    fi
  done
  component_fonts_check
}

component_fonts_check() {
  local source destination found=false missing=false

  fonts_check_relay_mono_dist || return 1

  for source in "${DOT_RELAY_MONO_FACES[@]}" "$DOT_FONTS_SOURCE_DIR"/*.otf "$DOT_FONTS_SOURCE_DIR"/*.ttf; do
    [[ -f "$source" && -s "$source" && ! -L "$source" ]] || continue
    found=true
    destination="$DOT_FONTS_INSTALL_DIR/${source##*/}"
    if [[ ! -f "$destination" || ! -s "$destination" ]]; then
      print_warning "Missing font ${source##*/}. Run dot init --only fonts."
      missing=true
    fi
  done
  [[ "$missing" == false ]] || return 1
  if [[ "$found" == false ]]; then
    print_info "No local font files in $(pretty_path "$DOT_FONTS_SOURCE_DIR")"
  else
    print_success "All supplied fonts are installed"
  fi
}
