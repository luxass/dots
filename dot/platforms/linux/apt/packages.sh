# shellcheck shell=bash
# apt_get ARGS...: run apt-get as root without interactive prompts.
apt_get() {
  run_as_root env DEBIAN_FRONTEND=noninteractive apt-get "$@"
}

# apt_upgradable_names: print the installed apt packages that have a newer
# version. A simulated upgrade needs no root and prints "Inst NAME ..." lines.
apt_upgradable_names() {
  local simulation

  simulation="$(LC_ALL=C apt-get -s -o Debug::NoLocking=1 upgrade)" || return 1
  awk '$1 == "Inst" { print $2 }' <<<"$simulation"
}

apt_package() {
  local action="$1" statuses
  shift
  case "$action" in
    install) apt_get install -y "$@" ;;
    upgrade) apt_get install -y --only-upgrade "$@" ;;
    uninstall) apt_get remove -y "$@" ;;
    installed)
      statuses="$(dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n')" || return 1
      awk '$1 == "ii" { print $2 }' <<<"$statuses"
      ;;
    outdated | outdated-all) apt_upgradable_names ;;
    refresh) apt_get update ;;
    upgrade-all) apt_get upgrade -y ;;
    *) return 1 ;;
  esac
}
