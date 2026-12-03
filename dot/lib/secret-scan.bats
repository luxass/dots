#!/usr/bin/env bats
# Secret scan: what counts as a finding, what is a placeholder, and the
# allowlist. Each test scans a throwaway Git repository.
#
# The fixture lines are put together at run time (key name in two halves), so
# this file holds no line that the scanner itself would report.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  unset_git_repository_environment
  repo="$DOT_TEST_TMP/repo"
  git init -q "$repo"
}

teardown() {
  cleanup_dot_test
}

# assignment KEY_START KEY_END VALUE: print `KEY = "VALUE"`.
assignment() {
  printf '%s%s = "%s"\n' "$1" "$2" "$3"
}

# scan: run the scanner on the fixture repository.
scan() {
  run secret_scan_findings "$repo"
}

@test "a repository without credentials has no findings" {
  printf 'name = "dot"\nretries = 3\n' >"$repo/settings.toml"

  scan
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "assignments are reported by path, line, and kind, never by value" {
  {
    printf '# settings\n'
    assignment pass word 'correct-horse-battery'
    assignment api _key 'AKIA-not-a-real-key'
    assignment auth _token 'ghp-not-a-real-value'
  } >"$repo/settings.toml"

  scan
  [ "$status" -eq 1 ]
  # An exact match: `run` also captures stderr, so a warning from awk fails
  # this. gawk warns about regexp escapes that other awks accept.
  [ "$output" = "settings.toml:2: possible password assignment
settings.toml:3: possible API or access key assignment
settings.toml:4: possible token or secret assignment" ]
  [[ "$output" != *correct-horse* && "$output" != *AKIA* && "$output" != *ghp-* ]] || false
}

@test "a private key header and credentials in a URL are reported" {
  printf -- '-----BEGIN %s KEY-----\n' 'OPENSSH PRIVATE' >"$repo/id_key"
  printf 'remote = https%suser:%s@example.com/repo.git\n' '://' 'not-a-real-value' >"$repo/remotes"

  scan
  [ "$status" -eq 1 ]
  [[ "$output" == *"id_key:1: possible private key"* ]] || false
  [[ "$output" == *"remotes:1: possible credentials in URL"* ]] || false
  [[ "$output" != *not-a-real-value* ]] || false
}

@test "placeholders, variable references, and empty values are not findings" {
  # shellcheck disable=SC2016 # the fixture holds literal $ references
  {
    assignment pass word ''
    assignment pass word '${DB_SECRET}'
    assignment api _key 'YOUR_API_KEY'
    assignment auth _token '<paste here>'
    assignment auth _token 'xxxxxxxx'
    assignment auth _token '...'
    printf 'remote = https%suser:%s@example.com/repo.git\n' '://' '$PASS'
  } >"$repo/example.env"

  scan
  [ "$status" -eq 0 ]
}

@test "in source code only a literal value is a finding" {
  {
    printf 'const api%s = loadKey();\n' Key
    printf 'const auth%s: string = process.env.TOKEN;\n' Token
    printf 'if (pass%s === other) {}\n' word
    printf 'const refresh%s = "%s";\n' Token 'literal-not-real'
  } >"$repo/client.ts"

  scan
  [ "$status" -eq 1 ]
  [ "$output" = "client.ts:4: possible token or secret assignment" ]
}

@test "ignored files are not scanned; untracked files are" {
  printf '.env\n' >"$repo/.gitignore"
  assignment pass word 'ignored-value' >"$repo/.env"

  scan
  [ "$status" -eq 0 ]

  assignment pass word 'untracked-value' >"$repo/notes.txt"
  scan
  [ "$status" -eq 1 ]
  [ "$output" = "notes.txt:1: possible password assignment" ]
}

@test "the allowlist excuses one exact line in one path" {
  local line digest
  line="$(assignment pass word 'documented-example')"
  mkdir "$repo/docs"
  printf '%s\n' "$line" >"$repo/docs/guide.md"
  printf '%s\n' "$line" >"$repo/other.md"
  digest="$(printf '%s' "$line" | sha256_digest)"
  printf '# Reviewed examples.\n%s  docs/guide.md\n' "${digest%% *}" >"$repo/.secret-scan-allowlist"

  scan
  [ "$status" -eq 1 ]
  [ "$output" = "other.md:1: possible password assignment" ]

  # Any edit to the line ends the exception.
  printf '%s # edited\n' "$line" >"$repo/docs/guide.md"
  scan
  [[ "$output" == *"docs/guide.md:1: possible password assignment"* ]] || false
}

@test "a directory that is not a Git repository is an error, not a clean scan" {
  mkdir "$DOT_TEST_TMP/plain"
  assignment pass word 'never-read' >"$DOT_TEST_TMP/plain/file"

  run secret_scan_findings "$DOT_TEST_TMP/plain"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Secret scan could not read repository files"* ]] || false
}

@test "report_secret_scan passes the scan status on: 0 clean, 1 findings, 2 not completed" {
  # shellcheck disable=SC2329 # report_secret_scan calls the stub
  secret_scan_findings() { return "$scan_status"; }

  scan_status=0 run report_secret_scan
  [ "$status" -eq 0 ]
  [[ "$output" == *"Secret scan passed"* ]] || false

  scan_status=1 run report_secret_scan
  [ "$status" -eq 1 ]
  [[ "$output" == *"Possible secrets found"* ]] || false

  scan_status=2 run report_secret_scan
  [ "$status" -eq 2 ]
  [[ "$output" == *"Secret scan did not complete"* ]] || false
}
