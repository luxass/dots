# shellcheck shell=bash
# Repository paths and managed versions. Constants only.
# Component order lives in component-registry.sh.

readonly STOW_DIR="$DOTFILES_DIR/stow"
# Native Stow packages. Keep runtime data outside these deployment trees.
STOW_PACKAGES=(fish git starship runtime-policy pi gh rex plannotator tinycast claude codex ripgrep)
readonly STOW_PACKAGES
# Brewfiles: packages/bundle (base) and packages/bundle.work (work, formulas only).
readonly PACKAGES_DIR="${DOT_PACKAGES_DIR:-$DOTFILES_DIR/packages}"
readonly STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot"
readonly BACKUP_ROOT="$STATE_DIR/backups"
# Packages that failed during init, for `dot retry-failed`. Local, never in Git.
readonly FAILED_PACKAGES_DIR="$STATE_DIR/failed-packages"

PNPM_HOME="${PNPM_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pnpm}"
readonly PNPM_HOME
# Major versions only. Renovate proposes the next major (renovate.json).
# renovate: datasource=npm depName=pnpm
readonly PNPM_INSTALL_VERSION="${PNPM_INSTALL_VERSION:-12}"
# renovate: datasource=npm depName=pnpm
readonly PNPM_UPDATE_TAG="${PNPM_UPDATE_TAG:-latest-12}"
# renovate: datasource=node-version depName=node versioning=node
readonly NODE_RUNTIME_VERSION="${NODE_RUNTIME_VERSION:-24}"
# renovate: datasource=npm depName=npm
readonly NPM_RUNTIME_VERSION="${NPM_RUNTIME_VERSION:-12}"
readonly CUA_DRIVER_INSTALL_URL="https://cua.ai/driver/install.sh"
readonly CUA_DRIVER_APP="/Applications/CuaDriver.app"
readonly BROWSE_INSTALL_URL="https://opencode.ai/browse/install"
# Managed pnpm globals as package:command.
PNPM_GLOBAL_PACKAGES=(
  "sfw:sfw"
  "npm@${NPM_RUNTIME_VERSION}:npm"
  "@earendil-works/pi-coding-agent:pi"
  "cf:cf"
  "coderabbit:coderabbit"
)
readonly PNPM_GLOBAL_PACKAGES
readonly SKILLS_DIR="$DOTFILES_DIR/shared/agents/skills"
readonly SKILLS_LOCK="$DOTFILES_DIR/shared/agents/.skill-lock.json"
readonly SKILLS_STATE_LOCK="${XDG_STATE_HOME:-$HOME/.local/state}/skills/.skill-lock.json"
