# shellcheck shell=bash
# First-party desktop releases for the x86_64 Arch component.

arch_apps_desktop_releases() {
  local phase="$1" failed=0

  # Microsoft's checksum: https://update.code.visualstudio.com/api/versions/1.151.1/linux-x64/stable
  # Keep the intact Microsoft archive so its launcher can find Electron.
  arch_apps_release "$phase" code 1.151.1 \
    https://vscode.download.prss.microsoft.com/dbazure/download/stable/5333c1dd678257d8b3d71cbd683e0923ad2d3d0d/code-stable-x64-1797643138.tar.gz \
    c1deb877948ed2fc6245ed022871e965c75111387ca7a379006008d5386e8255 tar.gz \
    VSCode-linux-x64/bin/code || failed=1

  # The raw executable avoids the vendor installer's XDG autostart entry and
  # systemd user unit. Arch's package named hex is a different tool.
  arch_apps_release "$phase" hex 3.9.1 \
    https://github.com/anomalyco/hex/releases/download/v3.9.1/hex-3.9.1-linux-x64 \
    c954afdfa9cc596fe56c4b8cd4f7c48a72544ff62c453c1ab85669a2d8a5889e raw hex || failed=1
  arch_apps_release "$phase" yaak 2026.10.0-beta.4 \
    https://github.com/mountain-loop/yaak/releases/download/v2026.10.0-beta.4/yaak_2026.10.0-beta.4_amd64.AppImage \
    5cf59e728fab4ee07de947bf8671bd45ccba5e49cd26603fcb720db9aa07ac42 appimage yaak || failed=1

  return "$failed"
}
