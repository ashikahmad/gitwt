#!/usr/bin/env bats

# Some tools (Claude Code's shell snapshots) copy the gitwt function into a new shell but
# none of the _gitwt_* helpers, nor _GITWT_DIR. gitwt then loads gitwt.sh again.
# GITWT_TEST_SHELL=zsh runs these in zsh, like the rest of the suite.

load 'test_helper'

setup() {
  setup_repo
  GITWT_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  TEST_SHELL="${GITWT_TEST_SHELL:-bash}"
  # Only the gitwt function, the way such a snapshot keeps it
  "$TEST_SHELL" -c 'source "$1/gitwt.sh"; typeset -f gitwt' _ "$GITWT_ROOT" > "$BATS_TEST_TMPDIR/snapshot.sh"
}

teardown() {
  teardown_repo
}

# Runs `gitwt <args>` in a fresh shell that has only the snapshot loaded.
_from_snapshot() {
  run "$TEST_SHELL" -c 'source "$1"; shift; gitwt "$@"' _ "$BATS_TEST_TMPDIR/snapshot.sh" "$@"
}

@test "snapshot without helpers: gitwt reloads gitwt.sh from ~/.config/gitwt" {
  mkdir -p "$HOME/.config"
  ln -s "$GITWT_ROOT" "$HOME/.config/gitwt"
  _from_snapshot ls -s
  assert_success
  assert_output --partial "$TEST_REPO"
}

@test "snapshot without helpers: _GITWT_DIR, when set, is where gitwt.sh reloads from" {
  export _GITWT_DIR="$GITWT_ROOT"
  _from_snapshot ls -s
  assert_success
  assert_output --partial "$TEST_REPO"
}

@test "snapshot without helpers and no gitwt.sh to reload: says so and fails" {
  _from_snapshot ls
  assert_failure 1
  assert_output --partial "gitwt: the rest of gitwt isn't loaded"
  assert_output --partial "$HOME/.config/gitwt/gitwt.sh"
  refute_output --partial "command not found"
}
