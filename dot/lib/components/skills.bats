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
