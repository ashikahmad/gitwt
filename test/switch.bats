#!/usr/bin/env bats
# docs/behaviour.md: "Naming a worktree" (TGT-*) and "gitwt switch" (SW-*)

load 'test_helper'

setup() { setup_repo; }
teardown() { teardown_repo; }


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

@test "SW-2 / TGT-2: a worktree's top folder: cd into it, by any spelling" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch "$(wt feat)"
  assert_success
  assert_output --partial "Switching to worktree: $(wt feat)"
  assert_output --partial "__PWD__:$(wt feat)"
  run "$GITWT_RUNNER" switch ../worktrees/myrepo/feat/
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
  # Through a symlink to it
  ln -s "$(wt feat)" "$TEST_WORK_DIR/link"
  run "$GITWT_RUNNER" switch "$TEST_WORK_DIR/link"
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "SW-2: the main repo's top folder, and ~ for your home folder" {
  git worktree add -b feat "$(wt feat)" HEAD
  cd "$(wt feat)"
  run "$GITWT_RUNNER" switch "$TEST_REPO"
  assert_success
  assert_output --partial "__PWD__:$TEST_REPO"
  HOME="$TEST_WORK_DIR" run "$GITWT_RUNNER" switch "~/worktrees/myrepo/feat"
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "SW-2: a detached worktree, by its path" {
  git worktree add --detach "$(wt det)" HEAD
  run "$GITWT_RUNNER" switch "$(wt det)"
  assert_success
  assert_output --partial "__PWD__:$(wt det)"
}

@test "SW-3: already at its top folder, named by path: stay and say so" {
  run "$GITWT_RUNNER" switch .
  assert_success
  assert_output --partial "Already at $TEST_REPO"
}

@test "TGT-3: switch to a path inside a worktree fails, naming its top folder" {
  git worktree add -b feat "$(wt feat)" HEAD
  mkdir "$(wt feat)/src"
  run "$GITWT_RUNNER" switch "$(wt feat)/src"
  assert_failure
  assert_output --partial "inside a worktree, not its top folder: $(wt feat)"
  assert_output --partial "To name the whole worktree: gitwt switch $(wt feat)"
  assert_output --partial "__PWD__:$TEST_REPO"
}

@test "TGT-5: a folder inside a bare main repo isn't a worktree, and names none" {
  git init -q --bare "$TEST_WORK_DIR/proj.git"
  git -C "$TEST_WORK_DIR/proj.git" worktree add -q -b trunk "$TEST_WORK_DIR/trunk"
  cd "$TEST_WORK_DIR/trunk"
  run "$GITWT_RUNNER" switch "$TEST_WORK_DIR/proj.git/refs"
  assert_failure
  assert_output --partial "not a worktree of this repo: $TEST_WORK_DIR/proj.git/refs"
  refute_output --partial "gitwt switch $TEST_WORK_DIR/proj.git"
}

@test "TGT-5: switch to a path that isn't a worktree fails" {
  mkdir "$TEST_WORK_DIR/plain"
  run "$GITWT_RUNNER" switch "$TEST_WORK_DIR/plain"
  assert_failure
  assert_output --partial "not a worktree of this repo: $TEST_WORK_DIR/plain"
  assert_output --partial "__PWD__:$TEST_REPO"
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

@test "SW-5: no target fails with usage" {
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

@test "Q12: a PATH copied from gitwt list works from another worktree" {
  git worktree add -b feat "$(wt feat)" HEAD
  git worktree add -b other "$(wt other)" HEAD
  cd "$(wt other)"
  local shown
  shown="$(HOME="$TEST_WORK_DIR" "$GITWT_RUNNER" list | awk '$1 == "feat" { print $NF }')"
  assert_equal "$shown" "~/worktrees/myrepo/feat"
  HOME="$TEST_WORK_DIR" run "$GITWT_RUNNER" switch "$shown"
  assert_success
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "TGT-9: a path in the style of 0.3.0's list is a branch name, so nothing of that name" {
  git worktree add -b feat "$(wt feat)" HEAD
  run "$GITWT_RUNNER" switch worktrees/myrepo/feat
  assert_failure
  assert_output --partial "no branch or worktree named 'worktrees/myrepo/feat'"
  assert_output --partial "gitwt list"
}

@test "TGT-10: a stale worktree, by branch or by its old folder, names gitwt remove" {
  git worktree add -b gone "$(wt gone)" HEAD
  rm -rf "$(wt gone)"
  run "$GITWT_RUNNER" switch gone
  assert_failure
  assert_output --partial "folder is gone"
  assert_output --partial "gitwt remove gone"
  run "$GITWT_RUNNER" switch "$(wt gone)"
  assert_failure
  assert_output --partial "folder is gone"
  assert_output --partial "gitwt remove gone"
}

@test "TGT-11: the detached label names gitwt switch with its path" {
  git worktree add --detach "$(wt det)" HEAD
  local sha
  sha="$(git rev-parse --short=7 HEAD)"
  run "$GITWT_RUNNER" switch "(detached:$sha)"
  assert_failure
  assert_output --partial "label 'gitwt list' shows for a detached worktree"
  assert_output --partial "To name it by its path: gitwt switch $(wt det)"
}
