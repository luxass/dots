# shellcheck shell=bash
# Secret scan: look for credentials in the files Git would publish. `dot
# secret-scan`, `dot doctor` (the git component), the pre-push hook, and CI
# run it. Reviewed exceptions live in .secret-scan-allowlist; there are no
# whole-file or directory exclusions.

# secret_scan_line_allowed ALLOWLIST PATH LINE: the allowlist has an entry for
# this exact source line (by SHA-256) and path. Returns 0 when allowed, 1 when
# not, and 2 when the allowlist cannot be read. Entries look like sha256sum
# output: "<digest>  <path>".
secret_scan_line_allowed() {
  local file="$1" digest entry

  [[ -f "$file" ]] || return 1

  digest="$(printf '%s' "$3" | sha256_digest)" || return 2
  digest="${digest%% *}"

  while IFS= read -r entry || [[ -n "$entry" ]]; do
    if [[ "$entry" == "$digest  $2" ]]; then
      return 0
    fi
  done <"$file" || return 2

  return 1
}

# secret_scan_findings [REPOSITORY]: scan the tracked and unignored files of a
# Git repository (default: the dotfiles) and print one "PATH:LINE: possible
# KIND" line per finding, never the credential value. Returns 0 for no
# findings, 1 for findings, and 2 for an execution error. Ignored files,
# submodules, and Git history are not scanned.
secret_scan_findings() {
  local repository="${1:-$DOTFILES_DIR}"
  local assignment url pattern matches_file findings status path number line finding
  assignment="(^|[^[:alnum:]_.$/-])(_?auth[_-]?token|([[:alnum:]_-]+[_-])?(api[_-]?key|access[_-]?key|passwd|password|secret)|(auth|access|refresh|bearer|api|session|oauth|github|gh|npm|openai|anthropic)[_-]?token|token|clientsecret|apikey|accesskey|idtoken)[\"']?[[:space:]]*[:=][[:space:]]*"
  url="://[^/[:space:]\"']*:[^/[:space:]\"']*@"
  pattern="($assignment|BEGIN [A-Z ]*PRIVATE KEY|$url)"

  matches_file="$(mktemp "${TMPDIR:-/tmp}/dot-secret-scan.XXXXXX")" || {
    print_error "Secret scan could not create its temporary file"
    return 2
  }
  # NUL-delimited paths keep colons and newlines in filenames unambiguous.
  if git -C "$repository" grep --untracked --no-color -nIizE "$pattern" >"$matches_file" 2>/dev/null; then
    :
  else
    status=$?
    rm -f "$matches_file" || return 2
    [[ "$status" -eq 1 ]] && return 0
    print_error "Secret scan could not read repository files"
    return 2
  fi

  if ! findings="$(
    while IFS= read -r -d '' path; do
      IFS= read -r -d '' number && IFS= read -r line || exit 2
      [[ "$number" =~ ^[0-9]+$ ]] || exit 2
      finding="$(printf '%s\n' "$line" | LC_ALL=C awk -v path="$path" -v assignment="$assignment" -v url="$url" '
    function placeholder(value) {
      return value == "" || value ~ /^\$[{A-Za-z_]/ || value ~ /^YOUR_[A-Z_]+$/ ||
        index(value, "process.env.") == 1 || index(value, "process.env[") == 1 ||
        index(value, "os.Getenv(") == 1 || index(value, "os.environ[") == 1 ||
        value ~ /^<[^<>]*>$/ || value ~ /^[xX]+$/ || value ~ /^[.][.][.]$/ || value == "…"
    }
    function value_of(text, quote, end) {
      sub(/^[[:space:]]+/, "", text)
      quote = substr(text, 1, 1)
      if (quote == "\"" || quote == sprintf("%c", 39) || quote == sprintf("%c", 96)) {
        text = substr(text, 2)
        end = index(text, quote)
        return end ? substr(text, 1, end - 1) : text
      }
      sub(/[[:space:],;)}`].*$/, "", text)
      return text
    }
    function category(line, path, rest, key, value, auth, colon, first) {
      if (toupper(line) ~ /BEGIN [A-Z ]*PRIVATE KEY/) return "private key"
      rest = line
      while (match(rest, url)) {
        auth = substr(rest, RSTART + 3, RLENGTH - 4)
        rest = substr(rest, RSTART + RLENGTH)
        colon = index(auth, ":")
        if (!placeholder(substr(auth, colon + 1))) return "credentials in URL"
      }
      rest = line
      while (match(tolower(rest), assignment)) {
        key = tolower(substr(rest, RSTART, RLENGTH))
        rest = substr(rest, RSTART + RLENGTH)
        # Equality tests and arrow functions are not credential assignments.
        if (rest ~ /^[=>]/) continue
        # YAML/JSON objects and lists are references, not scalar credentials.
        if (substr(rest, 1, 1) == "{" || substr(rest, 1, 1) == "[") continue
        # In source code, inspect literals, including typed defaults and backticks.
        if (path ~ /[.](ts|tsx|js|jsx|go)$/) {
          sub(/^[[:alnum:]_]+[[:space:]]*=[[:space:]]*/, "", rest)
          first = substr(rest, 1, 1)
          if (first != "\"" && first != sprintf("%c", 39) && first != sprintf("%c", 96)) continue
        }
        value = value_of(rest)
        if (placeholder(value)) continue
        if (key ~ /password|passwd/) return "password assignment"
        if (key ~ /api[_-]?key|access[_-]?key/) return "API or access key assignment"
        return "token or secret assignment"
      }
      return ""
    }
    { print category($0, path) }
  ')" || exit 2
      if [[ -n "$finding" ]]; then
        if secret_scan_line_allowed "$repository/.secret-scan-allowlist" "$path" "$line"; then
          continue
        else
          status=$?
          [[ "$status" -eq 1 ]] || exit 2
        fi
        printf '%s:%s: possible %s\n' "$path" "$number" "$finding"
      fi
    done <"$matches_file"
  )"; then
    rm -f "$matches_file" || return 2
    print_error "Secret scan could not classify repository files"
    return 2
  fi
  rm -f "$matches_file" || return 2
  [[ -z "$findings" ]] && return 0
  printf '%s\n' "$findings"
  return 1
}

# report_secret_scan: run the scan on the dotfiles and print the result.
# Returns the scan's status: 0 clean, 1 findings, 2 the scan did not complete.
report_secret_scan() {
  local status=0

  secret_scan_findings || status=$?
  case "$status" in
    0) print_success "Secret scan passed" ;;
    1) print_error "Possible secrets found" ;;
    *)
      print_error "Secret scan did not complete"
      status=2
      ;;
  esac
  return "$status"
}
