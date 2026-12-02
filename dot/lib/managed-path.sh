# shellcheck shell=bash
# The PATH order that dot and Fish share. Earlier entries win:
#   1. $PNPM_HOME/bin  standalone pnpm, Node.js, and pnpm globals such as pi
#   2. ~/.local/bin    the dot link, linux_extras tools, Cua Driver, and browse
# so a tool that dot manages through pnpm wins over another copy in
# ~/.local/bin, such as the pi that exe.dev's exeuntu image preinstalls. dot
# leaves such copies in place. Fish sets the same order in conf.d/paths.fish
# and conf.d/pnpm.fish, which loads later and so ends up first.

# The PATH dot started with, before export_managed_paths. Checks that ask
# whether the user's own shell finds something use it. Exported so that
# `dot update` keeps it when it restarts itself after a pull.
DOT_CALLER_PATH="${DOT_CALLER_PATH:-$PATH}"
export DOT_CALLER_PATH

# path_prepend DIR: move DIR to the front of PATH, or add it there. Other
# entries keep their order, empty entries included.
path_prepend() {
  local dir="${1%/}" entry entries=() result

  result="$dir"
  IFS=: read -r -a entries <<<"$PATH"
  for entry in ${entries[@]+"${entries[@]}"}; do
    [[ "${entry%/}" == "$dir" ]] && continue
    result+=":$entry"
  done
  export PATH="$result"
}

# export_managed_paths: put PNPM_HOME/bin, then ~/.local/bin, at the front of
# PATH. Safe to call again; every caller gets the same order.
export_managed_paths() {
  export PNPM_HOME
  path_prepend "$HOME/.local/bin"
  path_prepend "$PNPM_HOME/bin"
  hash -r
}

# caller_path_has DIR: DIR is on the PATH dot started with.
caller_path_has() {
  case ":$DOT_CALLER_PATH:" in
    *":${1%/}:"* | *":${1%/}/:"*) return 0 ;;
    *) return 1 ;;
  esac
}
