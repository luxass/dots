# shellcheck shell=bash
# Desktop apps and fonts that Homebrew installs on macOS and Arch does not package.
define_component arch_apps optional "First-party releases for Arch (VS Code, Yaak Beta, Monocraft)" pacman

# shellcheck source=../../platforms/linux/pacman/app-releases.sh
source "$DOT_ROOT/platforms/linux/pacman/app-releases.sh"
# shellcheck source=../../platforms/linux/pacman/desktop-releases.sh
source "$DOT_ROOT/platforms/linux/pacman/desktop-releases.sh"

arch_apps_run_phase() {
  local phase="$1" failed=0

  case "$(uname -m)" in
    x86_64) ;;
    *)
      print_warning "The first-party Arch releases in dot support x86_64 only"
      return 1
      ;;
  esac
  arch_apps_desktop_releases "$phase" || failed=1
  arch_apps_font_releases "$phase" || failed=1
  return "$failed"
}

component_arch_apps_install() { arch_apps_run_phase install; }
component_arch_apps_check() { arch_apps_run_phase check; }
