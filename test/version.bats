#!/usr/bin/env bats

load 'test_helper'

@test "gitwt version prints version string" {
  run "$GITWT_RUNNER" version
  assert_success
  assert_output --partial "gitwt "
  [[ "$output" =~ gitwt\ [0-9]+\.[0-9]+\.[0-9]+ ]]
}

@test "gitwt --version prints version string" {
  run "$GITWT_RUNNER" --version
  assert_success
  [[ "$output" =~ gitwt\ [0-9]+\.[0-9]+\.[0-9]+ ]]
}

@test "gitwt -v prints version string" {
  run "$GITWT_RUNNER" -v
  assert_success
  [[ "$output" =~ gitwt\ [0-9]+\.[0-9]+\.[0-9]+ ]]
}

# bash 3.2 can't be run here, so the check is tested on a copy of gitwt.sh that reads
# its bash major version as 3.
_as_bash3() {
  sed 's/BASH_VERSINFO\[0\]/3/' "$BATS_TEST_DIRNAME/../gitwt.sh" > "$BATS_TEST_TMPDIR/gitwt3.sh"
  ln -sfn "$BATS_TEST_DIRNAME/../lib" "$BATS_TEST_TMPDIR/lib"
  run bash -c "source '$BATS_TEST_TMPDIR/gitwt3.sh'; gitwt $1"
}

@test "bash older than 4: every command stops with the not-supported message" {
  local cmd
  for cmd in ls "new x" "sw main" "remove x" "move x" version help ""; do
    _as_bash3 "$cmd"
    assert_failure 1
    assert_output --partial "gitwt doesn't support bash"
    assert_output --partial "it needs zsh, or bash 4 or newer"
    assert_output --partial "https://ashikahmad.github.io/gitwt/docs/install/#whats-supported"
  done
}

@test "bash older than 4: nothing else runs, so no cryptic errors" {
  _as_bash3 ls
  refute_output --partial "invalid option"
  refute_output --partial "BRANCH"
  # Just the fact and the link: no advice to change shells
  assert_equal "${#lines[@]}" "2"
}

@test "bash 4+ and zsh: no not-supported message" {
  run bash -c "source '$BATS_TEST_DIRNAME/../gitwt.sh'; gitwt version"
  assert_success
  refute_output --partial "doesn't support"
  if command -v zsh >/dev/null; then
    run zsh -f -c "source '$BATS_TEST_DIRNAME/../gitwt.sh'; gitwt version"
    assert_success
    refute_output --partial "doesn't support"
  fi
}

@test "VH-2: gitwt help, -h, --help and gitwt alone print the command summary" {
  for args in help -h --help ""; do
    # shellcheck disable=SC2086
    run "$GITWT_RUNNER" $args
    assert_success
    assert_output --partial "Commands:"
  done
}

@test "VH-3: gitwt help <command> prints that command's usage, as <command> --help" {
  run "$GITWT_RUNNER" help move
  assert_success
  assert_output --partial "Usage: gitwt move"
  local via_help="$output"
  run "$GITWT_RUNNER" move --help
  assert_equal "$output" "$via_help"
}

@test "VH-3: an alias gives its command's usage; an unknown command fails as ALL-9" {
  run "$GITWT_RUNNER" help rm
  assert_success
  assert_output --partial "Usage: gitwt remove"
  run "$GITWT_RUNNER" help nwe
  assert_failure 1
  assert_output --partial "unknown command 'nwe'"
}

@test "VH-4: any other extra argument fails with usage" {
  run "$GITWT_RUNNER" version extra
  assert_failure 1
  assert_output --partial "Usage: gitwt version"
  run "$GITWT_RUNNER" help move extra
  assert_failure 1
  assert_output --partial "Usage: gitwt help"
}
