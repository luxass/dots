# shellcheck shell=bash
# pacman_is_partial_upgrade ARGS...: the arguments refresh the package lists
# (-y, --refresh) in sync mode (-S, --sync) without upgrading (-u,
# --sysupgrade), in any order or grouping, such as -Sy, -yS, or -S --refresh.
pacman_is_partial_upgrade() {
  local arg sync=false refresh=false upgrade=false

  for arg in "$@"; do
    case "$arg" in
      --sync) sync=true ;;
      --refresh) refresh=true ;;
      --sysupgrade) upgrade=true ;;
      --*) ;;
      -*)
        [[ "$arg" != *S* ]] || sync=true
        [[ "$arg" != *y* ]] || refresh=true
        [[ "$arg" != *u* ]] || upgrade=true
        ;;
    esac
  done
  [[ "$sync" == true && "$refresh" == true && "$upgrade" == false ]]
}

# pacman_as_root ARGS...: run pacman as root. Refuses a partial upgrade.
pacman_as_root() {
  if pacman_is_partial_upgrade "$@"; then
    print_error "Refusing 'pacman $*': refreshing without -u is a partial upgrade"
    return 1
  fi
  run_as_root pacman "$@"
}

# pacman_upgradable_names: print the installed pacman packages that have a
# newer version. checkupdates (pacman-contrib) downloads the package lists into
# a temporary copy of the database, so the answer is current and the system's
# own lists stay as they are: no partial upgrade. It needs no root, but it
# needs fakeroot (base-devel). It prints "NAME OLD -> NEW" lines and exits 0
# with updates, 2 without, and 1 on an error.
# Without them, as before the first dot init, pacman -Qu reads the lists of the
# last refresh and downloads nothing, so its answer may be stale. pacman -Qu
# exits 1 when nothing is upgradable.
pacman_upgradable_names() {
  local names status=0

  if command_exists checkupdates && command_exists fakeroot; then
    names="$(checkupdates --nocolor)" || status=$?
    case "$status" in
      0) awk '{ print $1 }' <<<"$names" ;;
      2) ;;
      *)
        print_error "checkupdates failed with exit status $status"
        return 1
        ;;
    esac
    return 0
  fi

  print_warning "checkupdates (pacman-contrib) or fakeroot is missing; pacman -Qu reads the package lists of the last refresh, so they may be stale"
  names="$(LC_ALL=C pacman -Quq 2>&1)" || status=$?
  if [[ "$status" -eq 1 && -z "$names" ]]; then
    return 0
  fi
  if [[ "$status" -ne 0 || "$names" == *[[:blank:]]* ]]; then
    print_error "pacman -Quq failed (status $status): $names"
    return 1
  fi
  printf '%s\n' "$names"
}

pacman_package() {
  local action="$1"
  shift
  case "$action" in
    install) pacman_as_root -S --needed --noconfirm "$@" ;;
    upgrade)
      print_info "Arch requires a full system upgrade (pacman -Syu)"
      pacman_as_root -Syu --needed --noconfirm "$@"
      ;;
    uninstall) pacman_as_root -R --noconfirm "$@" ;;
    installed) pacman -Qq ;;
    outdated | outdated-all) pacman_upgradable_names ;;
    refresh)
      print_info "pacman refreshes its package lists only with a full system upgrade (pacman -Syu)"
      pacman_as_root -Syu --noconfirm
      ;;
    upgrade-all) pacman_as_root -Syu --noconfirm ;;
    *) return 1 ;;
  esac
}
