#!/usr/bin/env bats

load 'test_helper'

setup() { setup_repo; }
teardown() { teardown_repo; }

@test "new: creates worktree at conventional path and cd's in" {
  run "$GITWT_RUNNER" new feat
  assert_success
  local expected="$TEST_WORK_DIR/worktrees/myrepo/feat"
  [[ -d "$expected" ]]
  assert_output --partial "__PWD__:$expected"
}

@test "new: multi-slash branch name gets slugified" {
  run "$GITWT_RUNNER" new fix/some-bug
  assert_success
  local expected="$TEST_WORK_DIR/worktrees/myrepo/fix-some-bug"
  [[ -d "$expected" ]]
  assert_output --partial "__PWD__:$expected"
}

@test "new: --from <base> creates branch off the specified base" {
  git checkout -b develop
  git checkout main
  run "$GITWT_RUNNER" new feat --from develop
  assert_success
  local expected="$TEST_WORK_DIR/worktrees/myrepo/feat"
  [[ -d "$expected" ]]
}

@test "NEW-31: --from that exists in no form fails" {
  run "$GITWT_RUNNER" new feat --from doesnotexist
  assert_failure
  assert_output --partial "no branch, remote branch, tag or commit by that name"
}

@test "new: --from as the last argument → usage error, no branch created" {
  run "$GITWT_RUNNER" new feat --from
  assert_failure
  assert_output --partial "--from needs a value"
  assert_output --partial "Usage:"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "new: --from alone → usage error" {
  run "$GITWT_RUNNER" new --from
  assert_failure
  assert_output --partial "--from needs a value"
}

@test "new: --from followed by another flag → usage error" {
  run "$GITWT_RUNNER" new feat --from --fetch
  assert_failure
  assert_output --partial "--from needs a value"
}

@test "new: --from= with an empty value → usage error, no branch created" {
  run "$GITWT_RUNNER" new feat --from=
  assert_failure
  assert_output --partial "--from needs a value"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "new: --from=<base> still works" {
  git branch develop
  run "$GITWT_RUNNER" new feat --from=develop
  assert_success
  assert_output --partial "Creating new branch 'feat' from 'develop'"
}

@test "new: existing branch attaches worktree and cd's in" {
  git branch existing
  run "$GITWT_RUNNER" new existing
  assert_success
  local expected="$TEST_WORK_DIR/worktrees/myrepo/existing"
  [[ -d "$expected" ]]
  assert_output --partial "Creating a worktree for 'existing'"
  assert_output --partial "__PWD__:$expected"
}

@test "NEW-6: an existing branch with --from fails" {
  git branch existing
  run "$GITWT_RUNNER" new existing --from main
  assert_failure 1
  assert_output --partial "'existing' already exists, and --from is only for new branches"
  assert_output --partial "gitwt new existing"
}

@test "NEW-1: a branch with a worktree: switch to it" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  git worktree add -b feat "$wt_path" HEAD

  run "$GITWT_RUNNER" new feat
  assert_success
  assert_output --partial "'feat' already has a worktree — switching to it"
  assert_output --partial "__PWD__:$wt_path"
}

@test "new: worktree path already exists on disk → error mentions gitwt list" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  mkdir -p "$wt_path"

  run "$GITWT_RUNNER" new feat
  assert_failure
  assert_output --partial "gitwt list"
}

@test "new: no branch name → usage error status 1" {
  run "$GITWT_RUNNER" new
  assert_failure
  assert_output --partial "Usage:"
}

@test "new: a/b/c branch → slug is a-b-c" {
  run "$GITWT_RUNNER" new a/b/c
  assert_success
  local expected="$TEST_WORK_DIR/worktrees/myrepo/a-b-c"
  [[ -d "$expected" ]]
  assert_output --partial "__PWD__:$expected"
}
