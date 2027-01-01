#!/usr/bin/env bats
# Shared skills links: install, check, and removal in a temporary HOME. The
# links point into the real repository, which these tests only read.

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

# skills_link_paths: the four links the component owns, one per line.
skills_link_paths() {
  skills_managed_links | cut -f 1
}

@test "skills install creates every link, and the check accepts them" {
  local link
  component_skills_install

  while IFS= read -r link; do
    [ -L "$link" ]
  done < <(skills_link_paths)
  [ "$(realpath "$HOME/.agents/skills")" = "$(realpath "$SKILLS_DIR")" ]
  [ "$(realpath "$HOME/.claude/skills")" = "$(realpath "$SKILLS_DIR")" ]
  # ~/.agents itself stays a real directory, so the skills CLI's other files stay local.
  [ -d "$HOME/.agents" ]
  [ ! -L "$HOME/.agents" ]

  run component_skills_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"Claude skills link"*"Agent skills link"*"Skills fallback lock link"*"Skills XDG lock link"* ]] || false
}

@test "skills install a second time changes nothing and prints nothing" {
  component_skills_install

  run component_skills_install
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$BACKUP_ROOT" ]
}

@test "skills install backs up a blocking file and a link at ~/.agents" {
  mkdir -p "$DOT_TEST_TMP/elsewhere"
  ln -s "$DOT_TEST_TMP/elsewhere" "$HOME/.agents"

  run component_skills_install
  [ "$status" -eq 0 ]
  [ -L "$BACKUP_ROOT/$DOT_RUN_ID/.agents" ]
  [ -d "$HOME/.agents" ]
  [ ! -L "$HOME/.agents" ]
  [ -d "$DOT_TEST_TMP/elsewhere" ]
}

@test "skills check fails and names the fix when a link is missing" {
  component_skills_install
  rm "$HOME/.claude/skills"

  run component_skills_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"Claude skills link is missing at ~/.claude/skills; run 'dot init --only skills'"* ]] || false
}

@test "skills_remove_links removes all four links and nothing else" {
  local link
  component_skills_install
  printf 'local\n' >"$HOME/.agents/notes.txt"

  skills_remove_links

  while IFS= read -r link; do
    [ ! -e "$link" ]
    [ ! -L "$link" ]
  done < <(skills_link_paths)
  [ -f "$HOME/.agents/notes.txt" ]
}

@test "skills_remove_links leaves a link that points somewhere else" {
  component_skills_install
  mkdir -p "$DOT_TEST_TMP/my-skills"
  rm "$HOME/.claude/skills"
  ln -s "$DOT_TEST_TMP/my-skills" "$HOME/.claude/skills"

  skills_remove_links

  [ "$(readlink "$HOME/.claude/skills")" = "$DOT_TEST_TMP/my-skills" ]
  [ ! -L "$HOME/.agents/skills" ]
}

@test "broken_link_fix sends every skills link to the skills component" {
  local link
  while IFS= read -r link; do
    [ "$(broken_link_fix "$link")" = 'dot init --only skills' ]
  done < <(skills_link_paths)
}

# create_skills_repository: a throwaway repository with two imported skills,
# Cua Driver, and a local skill, and an sfw stub that stands in for the skills
# CLI. The stub updates alpha in the HOME that it is given.
create_skills_repository() {
  local name
  unset_git_repository_environment
  repo="$DOT_TEST_TMP/repo"
  skills="$repo/skills"
  lock="$repo/.skill-lock.json"
  sfw_log="$DOT_TEST_TMP/sfw-calls"
  fetch_result=works
  export TMPDIR="$DOT_TEST_TMP/tmp"
  mkdir -p "$TMPDIR"
  for name in alpha beta cua-driver mine; do
    mkdir -p "$skills/$name"
    printf '%s v1\n' "$name" >"$skills/$name/SKILL.md"
  done
  printf 'old\n' >"$skills/alpha/OLD.md"
  printf '%s\n' '{"version":3,"skills":{"alpha":{"h":1},"beta":{"h":1},"cua-driver":{"h":1},"../mine":{"h":1}}}' >"$lock"
  git -C "$repo" init -q
  git -C "$repo" add .
  git -C "$repo" -c user.name=t -c user.email=t@example.com commit -qm init

  pnpm() { :; }
  sfw() {
    local argument scratch=""
    printf '%s\n' "$*" >>"$sfw_log"
    for argument in "$@"; do
      [[ "$argument" != HOME=* ]] || scratch="${argument#HOME=}"
    done
    [[ -n "$scratch" && "$scratch" != "$HOME" ]] || return 1
    case "$fetch_result" in
      none) return 0 ;;
      no-skill-file)
        rm "$scratch/.agents/skills/beta/SKILL.md"
        return 0
        ;;
    esac
    printf 'alpha v2\n' >"$scratch/.agents/skills/alpha/SKILL.md"
    rm "$scratch/.agents/skills/alpha/OLD.md"
    printf '%s\n' '{"version":3,"skills":{"alpha":{"h":2}}}' >"$scratch/.agents/.skill-lock.json"
    [[ "$fetch_result" != fails ]]
  }
}

# assert_skills_unchanged: the repository is clean and no scratch directory is left.
assert_skills_unchanged() {
  [ -z "$(git -C "$repo" status --porcelain)" ] || return 1
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "skills update applies fetched skills and the lock after a yes" {
  create_skills_repository
  DOT_YES=true run skills_update_imports "$skills" "$lock"
  [ "$status" -eq 0 ]
  output_has "Skills with updates: alpha" "review and commit"
  [ "$(cat "$skills/alpha/SKILL.md")" = "alpha v2" ]
  # A file that upstream dropped goes away too.
  [ ! -e "$skills/alpha/OLD.md" ]
  [ "$(jq .skills.alpha.h "$lock")" = 2 ]
  # Only alpha's two files and the lock changed.
  [ "$(git -C "$repo" status --porcelain | wc -l | tr -d ' ')" = 3 ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "skills update asks only for imported skills, never Cua Driver or a path" {
  create_skills_repository
  run skills_update_imports "$skills" "$lock"
  grep -q 'skills update --global --yes alpha beta$' "$sfw_log"
}

@test "skills update changes nothing without a yes" {
  create_skills_repository
  run skills_update_imports "$skills" "$lock"
  [ "$status" -eq 0 ]
  output_has "Skills with updates: alpha" "Apply these skill updates?"
  assert_skills_unchanged
}

@test "skills update changes nothing when the fetch fails or returns a broken skill" {
  create_skills_repository
  for fetch_result in fails no-skill-file; do
    DOT_YES=true run skills_update_imports "$skills" "$lock"
    [ "$status" -eq 0 ]
    output_has "nothing changed"
    assert_skills_unchanged
  done
}

@test "skills update says when everything is current" {
  create_skills_repository
  fetch_result=none
  DOT_YES=true run skills_update_imports "$skills" "$lock"
  [ "$status" -eq 0 ]
  output_has "Third-party skills are current"
  assert_skills_unchanged
}

@test "skills update keeps uncommitted edits and fetches nothing" {
  create_skills_repository
  printf 'my edit\n' >"$skills/beta/SKILL.md"
  DOT_YES=true run skills_update_imports "$skills" "$lock"
  [ "$status" -eq 0 ]
  output_has "uncommitted changes"
  [ "$(cat "$skills/beta/SKILL.md")" = "my edit" ]
  [ ! -e "$sfw_log" ]
}
