# shellcheck shell=bash
# Component registry. Everything dot sets up is a component: one file in
# file selected by load_components that calls define_component and defines
#   component_<name>_install   required; must be safe to run again
#   component_<name>_update    optional; `dot update` runs install when missing
#   component_<name>_check     required; what `dot doctor` runs
# A component that needs a sign-in or permission also defines
# component_<name>_pending and _finish (person-steps.sh).
# init, update, and doctor all walk DOT_COMPONENT_ORDER (component-runner.sh),
# so a tool cannot be installed by init and then forgotten by update or doctor.

# Run order for every phase. Later components may use what earlier ones installed.
DOT_COMPONENT_ORDER=(
  homebrew       # Homebrew itself (macOS)
  packages       # packages/bundle (+ bundle.work) on macOS, packages/apt or packages/pacman on Linux
  linux_extras   # tools the Linux lists lack, installed into ~/.local (Linux)
  onepassword    # 1Password app and CLI on Linux; app preference report everywhere
  tailscale      # Tailscale sign-in (macOS)
  stow           # Stow packages; before pnpm, so its install policy applies
  skills         # shared agent skills and their lock
  git            # private starter files, repository hooks and filters
  fish           # login shell and Fisher plugins
  pnpm           # standalone pnpm, Node.js, and pnpm globals such as sfw and pi
  arch_apps      # publisher releases of tools, apps, and fonts that Arch does not package
  rust           # rustup
  blood          # Blood toolchain (Linux; packages/bundle on macOS)
  gh             # GitHub CLI extensions (needs sfw)
  claude         # Claude Code sign-in
  cua            # Cua Driver
  browse         # browse: agent access to Chrome
  pi             # Merge MCP entries after the desktop tools are installed
  macos_defaults # macOS settings from macos/defaults.conf (macOS)
  fonts          # local font files
  rex            # Rex (missing installs only) and its configuration
)
readonly DOT_COMPONENT_ORDER

# Names defined so far, in definition order. load_components defines them in run order.
DOT_COMPONENTS=()
# Space-padded name lists set by --only and --skip (" a b "). Empty: no filter.
DOT_ONLY_COMPONENTS=""
DOT_SKIP_COMPONENTS=""
# Arguments that parse_component_options did not recognize, for its caller.
DOT_UNPARSED_ARGS=()

# define_component NAME required|optional TITLE [all|darwin|linux|pacman]: register a
# component. Call it once at the top of the component file. A required
# component stops init and update when its step fails, and its failed check
# fails doctor. Optional components warn and continue. The last argument names
# the platform the component runs on (default all); pacman means Arch Linux
# and its derivatives. Elsewhere the component is never selected.
define_component() {
  local name="$1" requirement="$2" title="$3" os="${4:-all}"

  if [[ ! "$name" =~ ^[a-z][a-z0-9_]*$ ]]; then
    print_error "Invalid component name '$name': use lowercase letters, digits, and _"
    return 1
  fi
  case "$requirement" in
    required | optional) ;;
    *)
      print_error "Invalid requirement '$requirement' for component $name: expected required or optional"
      return 1
      ;;
  esac
  if [[ -z "$title" ]]; then
    print_error "Component $name needs a title"
    return 1
  fi
  case "$os" in
    all | darwin | linux | pacman) ;;
    *)
      print_error "Invalid OS '$os' for component $name: expected all, darwin, linux, or pacman"
      return 1
      ;;
  esac

  printf -v "DOT_COMPONENT_REQUIREMENT__$name" '%s' "$requirement"
  printf -v "DOT_COMPONENT_TITLE__$name" '%s' "$title"
  printf -v "DOT_COMPONENT_OS__$name" '%s' "$os"
  DOT_COMPONENTS+=("$name")
}

component_is_defined() {
  local title_var="DOT_COMPONENT_TITLE__$1"
  [[ "$1" =~ ^[a-z][a-z0-9_]*$ && -n "${!title_var:-}" ]]
}

component_title() {
  local title_var="DOT_COMPONENT_TITLE__$1"
  printf '%s\n' "${!title_var}"
}

component_is_required() {
  local requirement_var="DOT_COMPONENT_REQUIREMENT__$1"
  [[ "${!requirement_var}" == required ]]
}

# component_os NAME: print the OS a component runs on: all, darwin, or linux.
component_os() {
  local os_var="DOT_COMPONENT_OS__$1"
  printf '%s\n' "${!os_var:-all}"
}

# component_name_width: print the length of the longest component name, for
# the name column of the tables that dot components and the summary print.
component_name_width() {
  local name width=9

  for name in ${DOT_COMPONENTS[@]+"${DOT_COMPONENTS[@]}"}; do
    [[ "${#name}" -le "$width" ]] || width="${#name}"
  done
  printf '%s\n' "$width"
}

# component_runs_here NAME: the component supports the detected platform.
component_runs_here() {
  local os
  os="$(component_os "$1")"
  [[ "$os" == all || "$os" == "$DOT_OS" || ("$os" == pacman && "$DOT_PACKAGE_MANAGER" == pacman) ]]
}

# component_phase_function NAME PHASE: print the function that runs a phase
# (install, update, check), or fail when there is none. update falls back to
# install, which every component keeps safe to run again.
component_phase_function() {
  local name="$1" phase="$2"

  if declare -F "component_${name}_$phase" >/dev/null; then
    printf '%s\n' "component_${name}_$phase"
  elif [[ "$phase" == update ]] && declare -F "component_${name}_install" >/dev/null; then
    printf '%s\n' "component_${name}_install"
  else
    return 1
  fi
}

# add_component_filter --only|--skip LIST: add the components in a
# comma-separated LIST to that filter. An unknown name or a list without names
# fails, so a typo never silently runs everything.
add_component_filter() {
  local option="$1" name names=() added=""

  # Split on commas and spaces. read does not expand globs.
  IFS=', ' read -r -a names <<<"$2"
  for name in ${names[@]+"${names[@]}"}; do
    [[ -n "$name" ]] || continue
    if ! component_is_defined "$name"; then
      print_error "Unknown component '$name' in $option (list them with: dot components)"
      return 1
    fi
    if [[ "$option" == --only ]] && ! component_runs_here "$name"; then
      print_warning "Component $name runs only on $(component_os "$name"); skipping it on $(platform_label)"
    fi
    added+="$name "
  done
  if [[ -z "$added" ]]; then
    print_error "Option $option needs a comma-separated list of components (list them with: dot components)"
    return 1
  fi
  if [[ "$option" == --only ]]; then
    DOT_ONLY_COMPONENTS="${DOT_ONLY_COMPONENTS:- }$added"
  else
    DOT_SKIP_COMPONENTS="${DOT_SKIP_COMPONENTS:- }$added"
  fi
}

# select_components ONLY_LIST SKIP_LIST: set which components run from two
# comma-separated lists. An empty list means no filter.
select_components() {
  DOT_ONLY_COMPONENTS=""
  DOT_SKIP_COMPONENTS=""
  [[ -z "$1" ]] || add_component_filter --only "$1" || return 1
  [[ -z "$2" ]] || add_component_filter --skip "$2" || return 1
}

# parse_component_options ARGS...: read the options init, update, and doctor
# share, and select the components: --only LIST and --skip LIST (also
# --only=LIST; repeat them to add names) and --dry-run. Every other argument
# lands in DOT_UNPARSED_ARGS for the command to handle or reject.
parse_component_options() {
  local option value

  DOT_ONLY_COMPONENTS=""
  DOT_SKIP_COMPONENTS=""
  DOT_UNPARSED_ARGS=()
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --dry-run) DOT_DRY_RUN=true ;;
      --only | --skip | --only=* | --skip=*)
        option="${1%%=*}"
        value=""
        if [[ "$1" == *=* ]]; then
          value="${1#*=}"
        elif [[ "$#" -ge 2 ]]; then
          value="$2"
          shift
        fi
        add_component_filter "$option" "$value" || return 1
        ;;
      *) DOT_UNPARSED_ARGS+=("$1") ;;
    esac
    shift
  done
}

# component_is_selected NAME: the component runs on this OS and with the
# current --only and --skip.
component_is_selected() {
  local name="$1"

  component_runs_here "$name" || return 1
  if [[ -n "$DOT_ONLY_COMPONENTS" && "$DOT_ONLY_COMPONENTS" != *" $name "* ]]; then
    return 1
  fi
  [[ "$DOT_SKIP_COMPONENTS" != *" $name "* ]]
}

# load_components: source the explicit implementation for every name in
# DOT_COMPONENT_ORDER, and check that each file defined its component with
# install and check steps.
load_components() {
  local name file

  for name in "${DOT_COMPONENT_ORDER[@]}"; do
    case "$name" in
      homebrew | macos_defaults) file="$DOT_ROOT/platforms/macos/$name.sh" ;;
      *) file="$DOT_LIB_DIR/components/$name.sh" ;;
    esac
    # shellcheck source=/dev/null
    source "$file" || return 1
    if ! component_is_defined "$name"; then
      print_error "Component file $file did not call define_component $name"
      return 1
    fi
    if ! declare -F "component_${name}_install" >/dev/null || ! declare -F "component_${name}_check" >/dev/null; then
      print_error "Component $name must define component_${name}_install and component_${name}_check"
      return 1
    fi
  done
}
