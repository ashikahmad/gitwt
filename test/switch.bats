#!/usr/bin/env bats
# docs/behaviour.md: "Naming a worktree" (TGT-*) and "gitwt switch" (SW-*)

load 'test_helper'

setup() { setup_repo; }
teardown() { teardown_repo; }

wt() { printf '%s\n' "$TEST_WORK_DIR/worktrees/myrepo/$1"; }

@test "SW-1 / TGT-1: a branch with a worktree: cd into it" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch feat
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "SW-1: the alias sw works" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" sw feat
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "SW-1: the main repo can be switched to" {
  git worktree add -b feat "$(wt feat)" HEAD
  cd "$(wt feat)"
  run "$GITWT_RUNNER" switch main
  assert_success
  assert_output --partial "__PWD__:$TEST_REPO"
}

@test "TGT-1: a local branch literally named origin/x" {
  git remote add origin "$TEST_WORK_DIR/r.git"
  git worktree add -b origin/x "$(wt origin-x)" HEAD
  run "$GITWT_RUNNER" switch origin/x
  assert_success
  assert_output --partial "__PWD__:$(wt origin-x)"
}

@test "SW-2 / TGT-4: a path fails, printing the cd to use" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch "$(wt feat)"
  assert_failure
  assert_output --partial "switch takes a branch; to go to a folder, use: cd $(wt feat)"
  run "$GITWT_RUNNER" switch .
  assert_failure
  assert_output --partial "cd ."
}

@test "SW-3: already at its top folder: stay and say so" {
  run "$GITWT_RUNNER" switch main
  assert_success
  assert_output --partial "Already at $TEST_REPO"
  assert_output --partial "__PWD__:$TEST_REPO"
}

@test "SW-4: in a subfolder of it: cd to its top folder" {
  git worktree add -b feat "$(wt feat)" HEAD
  mkdir "$(wt feat)/src"
  cd "$(wt feat)/src"
  run "$GITWT_RUNNER" switch feat
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "SW-5: no branch fails with usage" {
  run "$GITWT_RUNNER" switch
  assert_failure
  assert_output --partial "Usage: gitwt switch"
}

@test "TGT-6: a local branch with no worktree names gitwt new" {
  git branch orphan
  run "$GITWT_RUNNER" switch orphan
  assert_failure
  assert_output --partial "'orphan' has no worktree"
  assert_output --partial "gitwt new orphan"
}

@test "TGT-7: only a remote has it: names gitwt new" {
  git init -q --bare "$TEST_WORK_DIR/r.git"
  git remote add origin "$TEST_WORK_DIR/r.git"
  git push -q origin main:onlyremote
  git fetch -q origin
  run "$GITWT_RUNNER" switch onlyremote
  assert_failure
  assert_output --partial "only on a remote"
  assert_output --partial "gitwt new onlyremote"
}

@test "TGT-8: <remote>/<x>: names gitwt switch x when x has a worktree, else gitwt new" {
  git remote add origin "$TEST_WORK_DIR/r.git"
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch origin/feat
  assert_failure
  assert_output --partial "worktrees hold local branches"
  assert_output --partial "gitwt switch feat"
  run "$GITWT_RUNNER" switch origin/other
  assert_failure
  assert_output --partial "gitwt new origin/other"
}

@test "TGT-9: nothing of that name names gitwt list" {
  run "$GITWT_RUNNER" switch nothing
  assert_failure
  assert_output --partial "no branch or worktree named 'nothing'"
  assert_output --partial "gitwt list"
}

@test "TGT-9: a PATH as list shows it names the full path" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch worktrees/myrepo/feat
  assert_failure
  assert_output --partial "the path 'gitwt list' shows"
  assert_output --partial "cd $(wt feat)"
}

@test "TGT-10: a stale worktree names gitwt remove" {
  git worktree add -b gone "$(wt gone)" HEAD
  rm -rf "$(wt gone)"
  run "$GITWT_RUNNER" switch gone
  assert_failure
  assert_output --partial "folder is gone"
  assert_output --partial "gitwt remove gone"
}

@test "TGT-11: the detached label prints the cd to use" {
  git worktree add --detach "$(wt det)" HEAD
  local sha
  sha="$(git rev-parse --short=7 HEAD)"
  run "$GITWT_RUNNER" switch "(detached:$sha)"
  assert_failure
  assert_output --partial "label 'gitwt list' shows for a detached worktree"
  assert_output --partial "cd $(wt det)"
}
