# shellcheck shell=bash
# brew_without_cleanup ARGS...: run brew without its automatic cleanup or autoremove.
brew_without_cleanup() {
  HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_AUTOREMOVE=1 brew "$@"
}

brew_package() {
  local kind=--formula action="$2"
  [[ "$1" != cask ]] || kind=--cask
  shift 2
  case "$action" in
    install | upgrade | uninstall) brew_without_cleanup "$action" "$kind" "$@" ;;
    installed) brew list "$kind" -1 ;;
    outdated) brew outdated "$kind" --quiet ;;
    outdated-all) brew outdated ;;
    refresh) brew update ;;
    upgrade-all) brew_without_cleanup upgrade --yes ;;
    bundle) brew_without_cleanup bundle --file="$1" ;;
    *) return 1 ;;
  esac
}

brew_detect_type() {
  if brew info --json=v2 --formula "$1" >/dev/null 2>&1; then
    printf 'brew\n'
  elif brew info --json=v2 --cask "$1" >/dev/null 2>&1; then
    printf 'cask\n'
  else
    print_warning "Package '$1' is neither a formula nor a cask; assuming a formula"
    printf 'brew\n'
  fi
}
