# shellcheck shell=bash
# Snapshot and in-container checks shared by both headless Linux tests.
# commit_snapshot: make /home/tester/dots a Git repository with one commit.
# dot's git component and the secret scan need a repository, and a clean
# status keeps doctor's "uncommitted changes" warning meaningful. The new
# user has no Git configuration yet, so the commit names its author here.
commit_snapshot() {
  run_as_tester git init --quiet --initial-branch=main
  run_as_tester git add --all
  run_as_tester env \
    GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.invalid \
    GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.invalid \
    git commit --quiet --message "Snapshot under test"
}

# check_starship_cache: an interactive Fish starts without errors and caches
# Starship's init script. Older Ubuntu Fish 3.7 has no __fish_cache_dir, so
# starship.fish falls back to XDG_CACHE_HOME/fish (env.fish sets XDG_CACHE_HOME).
# headless-arch runs it too, so its messages start with HEADLESS_TEST_NAME, the
# name of the script that started the container.
check_starship_cache() {
  local errors status=0

  # TERM: sudo starts Fish without one, and Fish warns about the terminal.
  errors="$(run_as_tester env TERM=xterm-256color fish --interactive -c true 2>&1 >/dev/null)" || status=$?
  if [[ "$status" -ne 0 || -n "$errors" ]]; then
    echo "$HEADLESS_TEST_NAME: an interactive Fish exited with status $status and printed:" >&2
    printf '%s\n' "$errors" >&2
    return 1
  fi
  if [[ ! -s /home/tester/.cache/fish/starship_init.fish ]]; then
    echo "$HEADLESS_TEST_NAME: Starship's init cache is missing from ~/.cache/fish" >&2
    return 1
  fi
  echo "$HEADLESS_TEST_NAME: Fish caches Starship's init in ~/.cache/fish"
}

check_shell_tools() {
  # shellcheck disable=SC2016 # Fish expands $tool. type includes aliases.
  run_as_tester env TERM=xterm-256color fish --interactive -c '
    for tool in bat fd gh go git starship mise uv rustup op pnpm node
      if not type -q $tool
        echo "Missing command in interactive Fish: $tool" >&2
        exit 1
      end
    end
    op --version
  '
}

# run_as_tester COMMAND...: run a command as tester with no terminal on stdin,
# with ~/.local/bin ahead of PNPM_HOME/bin on PATH, as on exeuntu. env sets
# PATH, because sudo replaces it with secure_path.
run_as_tester() {
  sudo -u tester -H --preserve-env=GITHUB_TOKEN env \
    DEBIAN_FRONTEND=noninteractive \
    PATH=/home/tester/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/home/tester/.local/share/pnpm/bin \
    "$@" </dev/null
}

# snapshot_paths REPO: print the tracked and unignored files of a repository
# that exist in its working tree, NUL-separated. A tracked file that was
# deleted without a commit is still listed by Git, so it is filtered out here.
snapshot_paths() {
  local repo="$1" path

  while IFS= read -r -d '' path; do
    if [[ -e "$repo/$path" || -L "$repo/$path" ]]; then
      printf '%s\0' "$path"
    fi
  done < <(git -C "$repo" ls-files -z --cached --others --exclude-standard)
}

# snapshot_archive REPO: write a tar archive of snapshot_paths to stdout.
# --no-recursion: an untracked nested repository is listed as a directory, and
# its contents (ignored files included) must not follow it into the archive.
# COPYFILE_DISABLE and --no-xattrs keep macOS metadata out.
snapshot_archive() {
  snapshot_paths "$1" | COPYFILE_DISABLE=1 tar -C "$1" --no-xattrs --no-recursion --null -T - -cf -
}
