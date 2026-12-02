#!/usr/bin/env bats
# linux_extras: release lookups. curl is a stub, so nothing reaches the network.
# shellcheck disable=SC2329 # starship_latest_version calls the curl stub

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test ubuntu
}

teardown() {
  cleanup_dot_test
}

# stub_release_response: curl prints a release with tag_name first, then a body
# larger than a pipe buffer, like GitHub's JSON with its asset list.
stub_release_response() {
  curl() {
    printf '{\n  "tag_name": "v1.24.0",\n  "name": "v1.24.0",\n'
    head -c 300000 /dev/zero | tr '\0' 'x'
    printf '\n  "tag_name": "v0.0.1"\n}\n'
  }
}

@test "starship_latest_version prints the first tag without v and succeeds under pipefail" {
  stub_release_response

  set -o pipefail
  run starship_latest_version
  set +o pipefail
  [ "$status" -eq 0 ]
  [ "$output" = 1.24.0 ]
}

@test "starship_latest_version fails when the download fails" {
  curl() { return 22; }

  set -o pipefail
  run starship_latest_version
  set +o pipefail
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}
