#!/usr/bin/env bats
# Arguments every command shares: docs/behaviour.md, "Everywhere" (ALL-*)

load 'test_helper'

setup() { setup_repo; }
teardown() { teardown_repo; }

@test "ALL-1: an unknown flag fails with the command's usage" {
  for cmd in new switch remove move list version help; do
    run "$GITWT_RUNNER" "$cmd" x --frm
    assert_failure
    assert_output --partial "unknown option '--frm'"
    assert_output --partial "Usage: gitwt"
  done
}

@test "ALL-1: nothing else runs after an unknown flag" {
  run "$GITWT_RUNNER" new feat --frm
  assert_failure
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "ALL-2: more arguments than the command takes fail with usage" {
  run "$GITWT_RUNNER" new a b
  assert_failure
  assert_output --partial "too many arguments"
  run "$GITWT_RUNNER" switch a b
  assert_failure
  assert_output --partial "too many arguments"
  run "$GITWT_RUNNER" remove a b
  assert_failure
  assert_output --partial "too many arguments"
  run "$GITWT_RUNNER" version x
  assert_failure
  assert_output --partial "too many arguments"
}

@test "ALL-3: a flag that needs a value has none" {
  for args in "--from" "--from=" "--from --fetch"; do
    # shellcheck disable=SC2086
    run "$GITWT_RUNNER" new x $args
    assert_failure
    assert_output --partial "--from needs a value"
    assert_output --partial "Usage: gitwt new"
  done
}

@test "ALL-3: a flag that takes no value is given one" {
  run "$GITWT_RUNNER" new x --fetch=1
  assert_failure
  assert_output --partial "--fetch doesn't take a value"
}

@test "ALL-4: the same flag twice is the same as once; a second --from with another value fails" {
  run "$GITWT_RUNNER" new x --from main --from main
  assert_success
  run "$GITWT_RUNNER" new y --from main --from other
  assert_failure
  assert_output --partial "--from was given twice"
}

@test "ALL-5: flags before, after or between arguments are the same" {
  run "$GITWT_RUNNER" new --from main a
  assert_success
  run "$GITWT_RUNNER" new b --from=main
  assert_success
}

@test "ALL-6: everything after -- is an argument" {
  run "$GITWT_RUNNER" switch -- --frm
  assert_failure
  assert_output --partial "no branch or worktree named '--frm'"
}

@test "ALL-7: -h or --help after a command prints its usage and exits 0" {
  run "$GITWT_RUNNER" new x -h
  assert_success
  assert_output --partial "Usage: gitwt new"
  run git show-ref --verify --quiet refs/heads/x
  assert_failure
  run "$GITWT_RUNNER" remove --help
  assert_success
  assert_output --partial "Usage: gitwt remove"
}

@test "ALL-8: a missing required argument fails with usage" {
  for cmd in new switch remove move; do
    run "$GITWT_RUNNER" "$cmd"
    assert_failure
    assert_output --partial "Error:"
    assert_output --partial "Usage: gitwt"
  done
}

@test "ALL-9: an unknown command fails, suggesting the closest" {
  run "$GITWT_RUNNER" nwe foo
  assert_failure
  assert_output --partial "unknown command 'nwe'"
  assert_output --partial "Did you mean: gitwt new"
  assert_output --partial "Commands:"
}

@test "ALL-9: no suggestion when nothing is close" {
  run "$GITWT_RUNNER" frobnicate
  assert_failure
  assert_output --partial "unknown command 'frobnicate'"
  refute_output --partial "Did you mean"
}

@test "ALL-9: rm is an alias of remove, not an unknown command" {
  run "$GITWT_RUNNER" rm
  assert_failure
  assert_output --partial "Usage: gitwt remove"
  refute_output --partial "unknown command"
}

@test "ALL-10: outside a git repo every command says so; help and version still work" {
  cd "$TEST_WORK_DIR"
  for cmd in "new x" "switch x" "remove x" "move x" "list"; do
    # shellcheck disable=SC2086
    run "$GITWT_RUNNER" $cmd
    assert_failure
    assert_output --partial "Error: not inside a git repo."
  done
  run "$GITWT_RUNNER" help
  assert_success
  run "$GITWT_RUNNER" version
  assert_success
}

@test "ALL-12: a typo fails before anything else" {
  git remote add origin "$TEST_WORK_DIR/missing.git"
  run "$GITWT_RUNNER" new x --fetch --frm
  assert_failure
  assert_output --partial "unknown option '--frm'"
  refute_output --partial "Fetching"
}

@test "gitwt leaves no variables behind in your shell" {
  git init -q --bare -b main "$TEST_WORK_DIR/origin.git"
  git remote add origin "$TEST_WORK_DIR/origin.git"
  git push -q -u origin main
  git push -q origin main:feat
  git fetch -q origin
  local cmds='gitwt new origin/feat; gitwt new x --from origin/main; gitwt remove feat --branch; gitwt list'
  # Variable names before and after the commands; the ones gitwt's loader sets are expected
  run bash -c 'cd "$1"; source "$2/gitwt.sh"; compgen -v | sort > "$3/before"; '"$cmds"' >/dev/null 2>&1; cd "$1"; compgen -v | sort > "$3/after"' \
    _ "$TEST_REPO" "$BATS_TEST_DIRNAME/.." "$TEST_WORK_DIR"
  run comm -13 "$TEST_WORK_DIR/before" "$TEST_WORK_DIR/after"
  assert_output ""
  command -v zsh >/dev/null || return 0
  git worktree remove --force "$(wt x)"; git branch -D x >/dev/null
  run zsh -fc 'cd "$1"; source "$2/gitwt.sh"; print -l ${(ok)parameters} > "$3/before"; '"$cmds"' >/dev/null 2>&1; cd "$1"; print -l ${(ok)parameters} > "$3/after"' \
    _ "$TEST_REPO" "$BATS_TEST_DIRNAME/.." "$TEST_WORK_DIR"
  run comm -13 "$TEST_WORK_DIR/before" "$TEST_WORK_DIR/after"
  assert_output ""
}
