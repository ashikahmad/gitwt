#!/usr/bin/env bats
# docs/behaviour.md, "gitwt new": remote branches, --from forms and --fetch (NEW-*)

load 'test_helper'

setup() {
  setup_repo
  git init -q --bare -b main "$TEST_WORK_DIR/origin.git"
  git remote add origin "$TEST_WORK_DIR/origin.git"
  git push -q -u origin main
}
teardown() { teardown_repo; }


# Adds a commit to <branch> on <remote> (default origin) from another clone, so this repo
# only learns about it when it fetches. A new branch starts from the remote's main.
remote_commit() {
  local b="$1" bare="$TEST_WORK_DIR/${2:-origin}.git" c="$TEST_WORK_DIR/clone-${2:-origin}"
  [[ -d "$c" ]] || git clone -q "$bare" "$c"
  git -C "$c" fetch -q origin
  if git -C "$c" show-ref --verify --quiet "refs/remotes/origin/$b"; then
    git -C "$c" checkout -q -B "$b" "origin/$b"
  else
    git -C "$c" checkout -q -B "$b" origin/main
  fi
  git -C "$c" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$b on ${2:-origin}"
  git -C "$c" push -q origin "$b"
}

local_commit() { git -C "${2:-$TEST_REPO}" commit -q --allow-empty -m "$1 local"; }

# -----------------------------------------------------------------------------
# MARK: - a branch only a remote has
# -----------------------------------------------------------------------------

@test "NEW-7: a branch only one known remote has: track it, as of the last fetch" {
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new feat
  assert_success
  assert_output --partial "Creating 'feat' tracking 'origin/feat' (as of your last fetch)"
  assert_equal "$(git rev-parse --abbrev-ref feat@{upstream})" "origin/feat"
  assert_output --partial "__PWD__:$(wt feat)"
}

@test "NEW-8: several remotes have it; checkout.defaultRemote picks one" {
  git init -q --bare -b main "$TEST_WORK_DIR/up.git"
  git remote add up "$TEST_WORK_DIR/up.git"
  git push -q up main
  remote_commit feat; remote_commit feat up
  git fetch -q --all
  git config checkout.defaultRemote up
  run "$GITWT_RUNNER" new feat
  assert_success
  assert_equal "$(git rev-parse --abbrev-ref feat@{upstream})" "up/feat"
}

@test "NEW-9: several remotes have it and none is the default: fail naming each" {
  git init -q --bare -b main "$TEST_WORK_DIR/up.git"
  git remote add up "$TEST_WORK_DIR/up.git"
  git push -q up main
  remote_commit feat; remote_commit feat up
  git fetch -q --all
  run "$GITWT_RUNNER" new feat
  assert_failure 1
  assert_output --partial "on several remotes"
  assert_output --partial "gitwt new origin/feat"
  assert_output --partial "gitwt new up/feat"
}

@test "NEW-10: --from with a branch a remote has fails" {
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new feat --from main
  assert_failure 1
  assert_output --partial "'feat' already exists on 'origin'"
  assert_output --partial "add --fetch to refresh"
}

# -----------------------------------------------------------------------------
# MARK: - naming the remote
# -----------------------------------------------------------------------------

@test "NEW-11: origin/x with no local x: create x tracking it, folder x" {
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_equal "$(git rev-parse --abbrev-ref feat@{upstream})" "origin/feat"
  assert [ -d "$(wt feat)" ]
}

@test "NEW-12: origin/x not known: fail, naming --fetch" {
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_output --partial "'feat' is not on 'origin' as of your last fetch"
  assert_output --partial "gitwt new origin/feat --fetch"
}

@test "NEW-13: origin/x --fetch, and origin has no x" {
  run "$GITWT_RUNNER" new origin/feat --fetch
  assert_failure 1
  assert_output --partial "'origin' has no branch 'feat'"
}

@test "NEW-14: local x at the same commit: use it" {
  remote_commit feat
  git fetch -q origin
  git branch feat origin/feat
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "Creating a worktree for 'feat'"
}

@test "NEW-15: local x behind, no worktree: fast-forward and add" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat origin/feat
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "Fast-forwarded 'feat' by 1 commit(s)"
  assert_equal "$(git rev-parse feat)" "$(git rev-parse origin/feat)"
}

@test "NEW-15: if adding the worktree fails, x hasn't moved" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat origin/feat
  local old
  old="$(git rev-parse feat)"
  remote_commit feat
  git fetch -q origin
  mkdir -p "$(wt feat)"
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_equal "$(git rev-parse feat)" "$old"
}

@test "NEW-16: local x behind, has a worktree: fail, naming merge --ff-only" {
  remote_commit feat
  git fetch -q origin
  git worktree add -q --track -b feat "$(wt feat)" origin/feat
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_output --partial "'feat' is checked out at $(wt feat), 1 commit(s) behind 'origin/feat'"
  assert_output --partial "git -C $(wt feat) merge --ff-only origin/feat"
}

@test "NEW-17a: local x ahead: use it, noting so" {
  remote_commit feat
  git fetch -q origin
  git worktree add -q --track -b feat "$(wt feat)" origin/feat
  local_commit feat "$(wt feat)"
  cd "$TEST_REPO"
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "'feat' is 1 commit(s) ahead of 'origin/feat'"
  assert_output --partial "already has a worktree"
}

@test "NEW-17b: diverged: fail, naming both ways" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat origin/feat
  git worktree add -q "$(wt feat)" feat
  local_commit feat "$(wt feat)"
  remote_commit feat
  git fetch -q origin
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_output --partial "'feat' and 'origin/feat' have diverged"
  assert_output --partial "gitwt new <name> --from origin/feat"
}

@test "NEW-18: local x tracks something else: fail" {
  remote_commit feat
  remote_commit other
  git fetch -q origin
  git branch --track feat origin/other
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_output --partial "your 'feat' tracks 'origin/other', not 'origin/feat'"
}

@test "NEW-18: local x tracks a local branch: name it as a branch, not a ref" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat main
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  assert_output --partial "your 'feat' tracks your local 'main', not 'origin/feat'"
  refute_output --partial "refs/heads"
}

@test "NEW-19: local x with no upstream gets it, once the worktree is added" {
  remote_commit feat
  git fetch -q origin
  git branch --no-track feat origin/feat
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "'feat' now tracks 'origin/feat'"
  assert_equal "$(git rev-parse --abbrev-ref feat@{upstream})" "origin/feat"
}

@test "NEW-19: if the case fails, the upstream isn't changed" {
  remote_commit feat
  git fetch -q origin
  git branch --no-track feat origin/feat
  mkdir -p "$(wt feat)"
  run "$GITWT_RUNNER" new origin/feat
  assert_failure 1
  run git rev-parse --abbrev-ref feat@{upstream}
  assert_failure
}

@test "NEW-2 / NEW-20: a stale worktree's record is dropped and a fresh one added" {
  remote_commit feat
  git fetch -q origin
  git worktree add -q --track -b feat "$(wt feat)" origin/feat
  mv "$(wt feat)" "$TEST_WORK_DIR/moved-away"
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "dropped that record"
  assert [ -d "$(wt feat)" ]
}

@test "NEW-2: when the new folder is taken, the stale record is kept" {
  git worktree add -q -b feat "$TEST_WORK_DIR/elsewhere/feat" HEAD
  rm -rf "$TEST_WORK_DIR/elsewhere/feat"
  mkdir -p "$(wt feat)"
  run "$GITWT_RUNNER" new feat
  assert_failure 1
  refute_output --partial "dropped that record"
  run git worktree list --porcelain
  assert_output --partial "$TEST_WORK_DIR/elsewhere/feat"
}

@test "NEW-2: a locked stale record fails" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  git worktree lock "$(wt feat)"
  mv "$(wt feat)" "$TEST_WORK_DIR/moved-away"
  run "$GITWT_RUNNER" new feat
  assert_failure 1
  assert_output --partial "git worktree unlock"
}

@test "NEW-21: origin/x with --from fails" {
  run "$GITWT_RUNNER" new origin/feat --from main
  assert_failure 1
  assert_output --partial "--from is only for new branches, and 'origin/feat' isn't new"
}

@test "NEW-22: a local branch named origin/x wins over the remote's, with a note" {
  remote_commit feat
  git fetch -q origin
  git branch origin/feat main
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "using your local branch 'origin/feat', not the remote's 'feat'"
  assert_output --partial "git branch -m origin/feat <new-name>"
}

@test "NEW-23: a local branch named origin/x and no remote branch: use it" {
  git branch origin/feat main
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  refute_output --partial "Note:"
}

@test "NEW-22: --from origin/b, with a local branch named origin/b: use the local one, noting it" {
  remote_commit b
  git fetch -q origin
  git branch origin/b main
  run "$GITWT_RUNNER" new x --from origin/b
  assert_success
  assert_output --partial "using your local branch 'origin/b', not the remote's 'b'"
  assert_equal "$(git rev-parse x)" "$(git rev-parse refs/heads/origin/b)"
}

@test "NEW-23: a local branch named origin/x with a worktree: switch to it" {
  git branch origin/feat main
  git worktree add -q "$(wt origin-feat)" origin/feat
  run "$GITWT_RUNNER" new origin/feat
  assert_success
  assert_output --partial "already has a worktree"
}

@test "NEW-24: origin/HEAD isn't a branch" {
  run "$GITWT_RUNNER" new origin/HEAD
  assert_failure 1
  assert_output --partial "isn't a branch"
  run "$GITWT_RUNNER" new x --from origin/HEAD
  assert_failure 1
  assert_output --partial "isn't a branch"
}

# -----------------------------------------------------------------------------
# MARK: - a new branch
# -----------------------------------------------------------------------------

@test "NEW-25: a new branch starts from the current branch, with no upstream" {
  run "$GITWT_RUNNER" new feat
  assert_success
  assert_output --partial "Creating new branch 'feat' from 'main'"
  run git rev-parse --abbrev-ref feat@{upstream}
  assert_failure
}

@test "NEW-26: on a detached HEAD with no --from: fail" {
  git checkout -q --detach
  run "$GITWT_RUNNER" new feat
  assert_failure 1
  assert_output --partial "no current branch to start from"
  assert_output --partial "gitwt new feat --from <branch or commit>"
}

@test "NEW-27: up/x when up isn't a remote is an ordinary new branch" {
  run "$GITWT_RUNNER" new up/x
  assert_success
  assert_output --partial "new branch 'up/x'"
}

@test "NEW-28: --from a local branch wins over a tag of the same name" {
  git branch b
  local_commit "on b"
  git tag b
  git checkout -q main
  git reset -q --hard HEAD~1
  run "$GITWT_RUNNER" new x --from b
  assert_success
  assert_equal "$(git rev-parse x)" "$(git rev-parse refs/heads/b)"
}

@test "NEW-29: --from origin/b starts from the remote branch, no upstream" {
  remote_commit b
  git fetch -q origin
  run "$GITWT_RUNNER" new x --from origin/b
  assert_success
  assert_equal "$(git rev-parse x)" "$(git rev-parse origin/b)"
  run git rev-parse --abbrev-ref x@{upstream}
  assert_failure
}

@test "NEW-30: --from a tag or a commit" {
  git tag v1
  run "$GITWT_RUNNER" new x --from v1
  assert_success
  run "$GITWT_RUNNER" new y --from "$(git rev-parse --short HEAD)"
  assert_success
}

@test "NEW-31: --from b that only a remote has names --from origin/b" {
  remote_commit b
  git fetch -q origin
  run "$GITWT_RUNNER" new x --from b
  assert_failure 1
  assert_output --partial "--from origin/b"
}

@test "NEW-31a: --from origin/b that isn't known names --fetch" {
  run "$GITWT_RUNNER" new x --from origin/b
  assert_failure 1
  assert_output --partial "'b' is not on 'origin' as of your last fetch"
}

@test "NEW-49: an invalid branch name fails before anything is created" {
  run "$GITWT_RUNNER" new "a..b"
  assert_failure 1
  assert_output --partial "isn't a valid branch name"
  refute_output --partial "Creating"
}

@test "NEW-50: when adding the worktree fails, the new branch it made is gone too" {
  remote_commit feat
  git fetch -q origin
  mkdir -p "$(wt '')"
  chmod 555 "$(wt '')"
  run "$GITWT_RUNNER" new feat
  assert_failure 1
  run "$GITWT_RUNNER" new fresh
  assert_failure 1
  chmod 755 "$(wt '')"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
  run git show-ref --verify --quiet refs/heads/fresh
  assert_failure
  run git config --get branch.feat.remote
  assert_failure
}

# -----------------------------------------------------------------------------
# MARK: - --fetch
# -----------------------------------------------------------------------------

@test "NEW-4: x --fetch, behind with no worktree: fetch and fast-forward" {
  git branch --track feat origin/main
  remote_commit main
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "Fetching 'origin'"
  assert_output --partial "Fast-forwarded 'feat'"
  assert_equal "$(git rev-parse feat)" "$(git rev-parse origin/main)"
}

@test "NEW-4: x --fetch, behind with a worktree: fail for safety" {
  remote_commit feat
  git fetch -q origin
  git worktree add -q --track -b feat "$(wt feat)" origin/feat
  remote_commit feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "merge --ff-only origin/feat"
}

@test "NEW-4: x --fetch, already up to date with a worktree: switch" {
  remote_commit feat
  git fetch -q origin
  git worktree add -q --track -b feat "$(wt feat)" origin/feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "already has a worktree"
}

@test "NEW-4a: x --fetch, upstream gone after the fetch: use x, noting it" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat origin/feat
  git push -q origin --delete feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "'origin/feat' no longer exists"
}

@test "NEW-5: x --fetch with no upstream: nothing fetched, with how to track" {
  remote_commit feat
  git fetch -q origin
  git branch --no-track feat origin/feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "'feat' has no remote upstream, so nothing was fetched"
  assert_output --partial "git branch -u origin/feat feat"
  refute_output --partial "Fetching"
}

@test "NEW-32: x --fetch, and the fetch brings x: track it" {
  remote_commit feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "Creating 'feat' tracking 'origin/feat' at"
  refute_output --partial "as of your last fetch"
}

@test "NEW-33: a new branch with --fetch starts from the base's upstream when it's behind" {
  remote_commit main
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "'main' is 1 commit(s) behind 'origin/main'; starting from 'origin/main'"
  assert_equal "$(git rev-parse feat)" "$(git rev-parse origin/main)"
  run git rev-parse --abbrev-ref feat@{upstream}
  assert_failure
}

@test "NEW-33: an upstream with another name (dev tracks origin/develop)" {
  remote_commit develop
  git fetch -q origin
  git branch --track dev origin/develop
  remote_commit develop
  run "$GITWT_RUNNER" new feat --from dev --fetch
  assert_success
  assert_output --partial "starting from 'origin/develop'"
}

@test "NEW-34: base and upstream diverged: fail" {
  local_commit main
  remote_commit main
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "'main' and 'origin/main' have diverged"
  assert_output --partial "gitwt new feat --from origin/main"
}

@test "NEW-35: the base has no remote upstream: start from it, noting so" {
  git branch --unset-upstream main
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_output --partial "'main' has no remote upstream"
}

@test "NEW-35: the base's upstream is gone: start from the local base, noting it" {
  remote_commit base
  git fetch -q origin
  git branch --track base origin/base
  git push -q origin --delete base
  run "$GITWT_RUNNER" new x --from base --fetch
  assert_success
  assert_output --partial "'origin/base' no longer exists"
  assert_equal "$(git rev-parse x)" "$(git rev-parse base)"
}

@test "NEW-36: --from origin/b --fetch starts from it as just fetched" {
  remote_commit b
  run "$GITWT_RUNNER" new x --from origin/b --fetch
  assert_success
  assert_equal "$(git rev-parse x)" "$(git rev-parse origin/b)"
  run "$GITWT_RUNNER" new y --from origin/nope --fetch
  assert_failure 1
  assert_output --partial "'origin' has no branch 'nope'"
}

@test "NEW-37: --from a tag --fetch fetches it by name, even on a commit no branch reaches" {
  local c="$TEST_WORK_DIR/clone-tag"
  git clone -q "$TEST_WORK_DIR/origin.git" "$c"
  git -C "$c" checkout -q --detach
  git -C "$c" -c user.email=t@t -c user.name=t commit -q --allow-empty -m side
  git -C "$c" tag v-side
  git -C "$c" push -q origin v-side
  run "$GITWT_RUNNER" new x --from v-side --fetch
  assert_success
  assert_equal "$(git rev-parse x)" "$(git -C "$c" rev-parse v-side)"
}

@test "NEW-37: a tag that moved on the remote fails, naming --force" {
  git tag v1
  git push -q origin v1
  local c="$TEST_WORK_DIR/clone-tag"
  git clone -q "$TEST_WORK_DIR/origin.git" "$c"
  git -C "$c" -c user.email=t@t -c user.name=t commit -q --allow-empty -m moved
  git -C "$c" tag -f v1 >/dev/null
  git -C "$c" push -q -f origin v1
  run "$GITWT_RUNNER" new x --from v1 --fetch
  assert_failure 1
  assert_output --partial "tag 'v1' on 'origin' differs from yours"
  assert_output --partial "To keep yours: gitwt new x --from v1"
  assert_output --partial "git fetch origin --force tag v1"
}

@test "NEW-37: --from a commit the fetch brings: fetch, then start from it" {
  remote_commit main
  local sha
  sha="$(git -C "$TEST_WORK_DIR/clone-origin" rev-parse HEAD)"
  run git cat-file -e "$sha^{commit}"
  assert_failure
  run "$GITWT_RUNNER" new x --from "$sha" --fetch
  assert_success
  assert_equal "$(git rev-parse x)" "$sha"
  run git config --get branch.x.remote
  assert_failure
}

@test "NEW-37: --from a tag only you have, with --fetch: use yours, noting it" {
  git tag mine
  run "$GITWT_RUNNER" new x --from mine --fetch
  assert_success
  assert_output --partial "'origin' doesn't have tag 'mine'; using yours."
  assert_equal "$(git rev-parse x)" "$(git rev-parse mine)"
}

@test "NEW-38: --from b --fetch where only a remote has b fails before fetching" {
  remote_commit b
  git fetch -q origin
  run "$GITWT_RUNNER" new x --from b --fetch
  assert_failure 1
  assert_output --partial "--from origin/b --fetch"
  refute_output --partial "Fetching"
}

@test "NEW-39: --from b --fetch, and after the fetch a remote has x: fail" {
  remote_commit x
  run "$GITWT_RUNNER" new x --from main --fetch
  assert_failure 1
  assert_output --partial "'x' already exists on 'origin'"
}

@test "NEW-40 / NEW-42: --fetch contacts only the remotes involved" {
  git remote add broken "$TEST_WORK_DIR/does-not-exist.git"
  remote_commit feat
  run "$GITWT_RUNNER" new origin/feat --fetch
  assert_success
  refute_output --partial "broken"
  run "$GITWT_RUNNER" new other --fetch
  assert_success
  refute_output --partial "broken"
}

@test "NEW-41: x --fetch contacts only x's upstream remote" {
  git init -q --bare -b main "$TEST_WORK_DIR/up.git"
  git remote add up "$TEST_WORK_DIR/up.git"
  git push -q up main
  remote_commit feat up
  git fetch -q up
  git branch --track feat up/feat
  git remote set-url origin "$TEST_WORK_DIR/does-not-exist.git"
  remote_commit feat up
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  refute_output --partial "'origin'"
  assert_equal "$(git rev-parse feat)" "$(git -C "$TEST_WORK_DIR/clone-up" rev-parse feat)"
}

@test "NEW-43: --from <remote>/b --fetch fetches that remote too" {
  git init -q --bare -b main "$TEST_WORK_DIR/up.git"
  git remote add up "$TEST_WORK_DIR/up.git"
  git push -q up main
  remote_commit b up
  run "$GITWT_RUNNER" new x --from up/b --fetch
  assert_success
  assert_equal "$(git rev-parse x)" "$(git -C "$TEST_WORK_DIR/clone-up" rev-parse b)"
}

@test "NEW-44: a failed fetch fails before anything else" {
  git remote set-url origin "$TEST_WORK_DIR/does-not-exist.git"
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "couldn't fetch 'origin'"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "NEW-44: a failed fetch for an existing branch fails before adding anything" {
  remote_commit feat
  git fetch -q origin
  git branch --track feat origin/feat
  git remote set-url origin "$TEST_WORK_DIR/does-not-exist.git"
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "couldn't fetch 'origin'"
  assert [ ! -e "$(wt feat)" ]
}

@test "NEW-45: a repo with no remotes: fail, naming gitwt new x without --fetch" {
  git remote remove origin
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "no remote to fetch"
  assert_output --partial "gitwt new feat"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "NEW-45: no fetch remote and x unknown: fail" {
  git remote rename origin a
  git init -q --bare "$TEST_WORK_DIR/b.git"
  git remote add b "$TEST_WORK_DIR/b.git"
  run "$GITWT_RUNNER" new feat --fetch
  assert_failure 1
  assert_output --partial "no remote to fetch"
  assert_output --partial "gitwt new a/feat --fetch"
  assert_output --partial "gitwt new b/feat --fetch"
}

@test "NEW-46: a single-branch clone fetches x by name" {
  remote_commit feat
  local sb="$TEST_WORK_DIR/single"
  git clone -q --single-branch --branch main "$TEST_WORK_DIR/origin.git" "$sb"
  git -C "$sb" config user.email t@t; git -C "$sb" config user.name t
  cd "$sb"
  run "$GITWT_RUNNER" new origin/feat --fetch
  assert_success
  # git can't resolve @{upstream} when the fetch config doesn't map it, but pull uses this
  assert_equal "$(git -C "$sb" config branch.feat.remote)" "origin"
  assert_equal "$(git -C "$sb" config branch.feat.merge)" "refs/heads/feat"
  assert_equal "$(git -C "$sb" rev-parse feat)" "$(git -C "$sb" rev-parse refs/remotes/origin/feat)"
}

@test "NEW-46: in a single-branch clone, --fetch on a tracked branch fast-forwards it" {
  remote_commit feat
  local sb="$TEST_WORK_DIR/single"
  git clone -q --single-branch --branch main "$TEST_WORK_DIR/origin.git" "$sb"
  git -C "$sb" config user.email t@t; git -C "$sb" config user.name t
  cd "$sb"
  run "$GITWT_RUNNER" new origin/feat --fetch
  assert_success
  git worktree remove "$TEST_WORK_DIR/worktrees/single/feat"
  remote_commit feat
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  refute_output --partial "no remote upstream"
  assert_equal "$(git rev-parse feat)" "$(git -C "$TEST_WORK_DIR/clone-origin" rev-parse feat)"
}

@test "NEW-46: in a single-branch clone, a bare x and --from origin/b are fetched by name" {
  remote_commit feat
  remote_commit base
  local sb="$TEST_WORK_DIR/single"
  git clone -q --single-branch --branch main "$TEST_WORK_DIR/origin.git" "$sb"
  git -C "$sb" config user.email t@t; git -C "$sb" config user.name t
  cd "$sb"
  run "$GITWT_RUNNER" new feat --fetch
  assert_success
  assert_equal "$(git config branch.feat.remote)" "origin"
  assert_equal "$(git rev-parse feat)" "$(git -C "$TEST_WORK_DIR/clone-origin" rev-parse feat)"
  cd "$sb"
  run "$GITWT_RUNNER" new x --from origin/base --fetch
  assert_success
  assert_equal "$(git rev-parse x)" "$(git -C "$TEST_WORK_DIR/clone-origin" rev-parse base)"
}

# -----------------------------------------------------------------------------
# MARK: - setup
# -----------------------------------------------------------------------------

@test "SETUP-3: an unapproved script without a terminal prints the approve command, exit 0" {
  mkdir -p .gitwt
  printf '#!/bin/sh\necho ran\n' > .gitwt/post-create
  chmod +x .gitwt/post-create
  git add .gitwt; git commit -qm setup
  run "$GITWT_RUNNER" new feat </dev/null
  assert_success
  assert_output --partial "git config gitwt.postCreateApproved $(git hash-object .gitwt/post-create)"
  assert_output --partial "To run it by hand: (cd $(wt feat) && ./.gitwt/post-create)"
  refute_line "ran"
}
