#!/usr/bin/env bats

load 'test_helper'

setup() { setup_repo; }
teardown() { teardown_repo; }

@test "remove: removes worktree dir" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  git worktree add -b feat "$wt_path" HEAD

  run "$GITWT_RUNNER" remove feat
  assert_success
  [[ ! -d "$wt_path" ]]
}

@test "remove: --branch also deletes the local branch" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  git worktree add -b feat "$wt_path" HEAD

  run "$GITWT_RUNNER" remove feat --branch
  assert_success
  assert_output --partial "deleted"
  ! git show-ref --verify --quiet "refs/heads/feat"
}

@test "RM-10: --branch with commits that would be lost fails before removing anything" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  git worktree add -b feat "$wt_path" HEAD
  touch "$wt_path/newfile"
  git -C "$wt_path" add newfile
  git -C "$wt_path" commit -m "unmerged"

  run "$GITWT_RUNNER" remove feat --branch
  assert_failure 1
  assert_output --partial "'feat' has 1 commit(s) not in 'main'"
  assert_output --partial "gitwt remove feat --branch --force"
  assert_output --partial "To keep the branch: gitwt remove feat"
  assert [ -d "$wt_path" ]
  git show-ref --verify --quiet refs/heads/feat
}

@test "remove: branch has no worktree → error" {
  git branch orphan

  run "$GITWT_RUNNER" remove orphan
  assert_failure
  assert_output --partial "'orphan' has no worktree"
  assert_output --partial "gitwt remove orphan --branch"
}

@test "remove: no branch name → usage error" {
  run "$GITWT_RUNNER" remove
  assert_failure
  assert_output --partial "Usage:"
}

@test "remove: when inside worktree, cd back to main repo" {
  local wt_path="$TEST_WORK_DIR/worktrees/myrepo/feat"
  git worktree add -b feat "$wt_path" HEAD

  # Run the wrapper from inside the worktree
  cd "$wt_path"
  run "$GITWT_RUNNER" remove feat
  assert_success
  assert_output --partial "__PWD__:$TEST_REPO"
}

# -----------------------------------------------------------------------------
# MARK: - protecting ignored files (TASK-001)
# -----------------------------------------------------------------------------

WT_FEAT() { echo "$TEST_WORK_DIR/worktrees/myrepo/feat"; }

# Ignores and lists the given patterns, then creates the worktree with gitwt so listed files are copied.
include_and_new() {
  printf '%s\n' "$@" > .gitignore
  printf '%s\n' "$@" > .worktreeinclude
  git add .gitignore .worktreeinclude
  git commit -qm "include config"
}

@test "protect: an unchanged copy of a listed file doesn't block removal" {
  include_and_new .env
  echo SECRET > .env
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  assert [ -f "$(WT_FEAT)/.env" ]

  run "$GITWT_RUNNER" remove feat
  assert_success
  refute_output --partial "Error"
  refute_output --partial "Note: also deleting"
  assert [ ! -d "$(WT_FEAT)" ]
}

@test "protect: a listed file changed in the worktree blocks removal" {
  include_and_new .env
  echo SECRET > .env
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  echo EDITED > "$(WT_FEAT)/.env"

  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "would lose files listed in .worktreeinclude"
  assert_output --partial "diff '$TEST_REPO/.env' '$(WT_FEAT)/.env'"
  assert_output --partial "gitwt remove feat --force"
  assert_equal "$(cat "$(WT_FEAT)/.env")" "EDITED"
}

@test "protect: a listed file only in the worktree blocks removal, with a copy command" {
  include_and_new "config/*.json"
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  mkdir -p "$(WT_FEAT)/config"
  echo '{}' > "$(WT_FEAT)/config/local.json"

  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "Only in this worktree"
  assert_output --partial "mkdir -p '$TEST_REPO/config' && cp -p '$(WT_FEAT)/config/local.json' '$TEST_REPO/config/local.json'"
  refute_output --partial "isn't ignored in the main repo"
  assert [ -f "$(WT_FEAT)/config/local.json" ]
}

@test "protect: warns when a worktree-only file isn't ignored in the main repo" {
  echo local.cfg > .worktreeinclude
  git add .worktreeinclude; git commit -qm include
  git switch -qc feat
  echo local.cfg > .gitignore
  git add .gitignore; git commit -qm "ignored on this branch only"
  git switch -q main
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  echo x > "$(WT_FEAT)/local.cfg"

  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "cp -p '$(WT_FEAT)/local.cfg' '$TEST_REPO/local.cfg'"
  assert_output --partial "'local.cfg' isn't ignored in the main repo"
}

@test "protect: file names with spaces and quotes are quoted in the commands" {
  include_and_new "it's a file.txt"
  echo a > "it's a file.txt"
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  echo b > "$(WT_FEAT)/it's a file.txt"

  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "diff '$TEST_REPO/it'\\''s a file.txt' '$(WT_FEAT)/it'\\''s a file.txt'"
}

@test "protect: --force removes despite listed files and uncommitted changes" {
  include_and_new .env
  echo SECRET > .env
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  echo EDITED > "$(WT_FEAT)/.env"
  echo wip > "$(WT_FEAT)/untracked.txt"

  run "$GITWT_RUNNER" remove feat --force
  assert_success
  assert [ ! -d "$(WT_FEAT)" ]
}

@test "protect: unlisted ignored files are mentioned in one line, without blocking" {
  include_and_new .env "node_modules/" "dist/" "*.log" "tmp/"
  printf '.env\n' > .worktreeinclude
  git add .worktreeinclude; git commit -qm "only .env listed"
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  mkdir -p "$(WT_FEAT)/node_modules/a" "$(WT_FEAT)/dist" "$(WT_FEAT)/tmp"
  touch "$(WT_FEAT)/node_modules/a/i.js" "$(WT_FEAT)/dist/out.js" "$(WT_FEAT)/debug.log" "$(WT_FEAT)/tmp/x"

  run "$GITWT_RUNNER" remove feat
  assert_success
  assert_output --partial "Note: also deleting ignored files: "
  assert_output --partial "and 1 more"
  refute_output --partial "list them in .worktreeinclude"
  assert [ ! -d "$(WT_FEAT)" ]
}

@test "protect: without .worktreeinclude, suggests adding one" {
  echo .env > .gitignore
  git add .gitignore; git commit -qm ignore
  git worktree add -q -b feat "$(WT_FEAT)" HEAD
  echo x > "$(WT_FEAT)/.env"

  run "$GITWT_RUNNER" remove feat
  assert_success
  assert_output --partial "Note: also deleting ignored files: .env"
  assert_output --partial "list them in .worktreeinclude"
}

@test "remove: the main repo's own branch is refused" {
  run "$GITWT_RUNNER" remove main
  assert_failure 1
  assert_output --partial "the main repo, which can't be removed"
  refute_output --partial "--force"
  assert [ -d "$TEST_REPO/.git" ]
}

@test "remove: a refused removal leaves you inside the worktree" {
  include_and_new .env
  echo SECRET > .env
  "$GITWT_RUNNER" new feat </dev/null >/dev/null
  echo EDITED > "$(WT_FEAT)/.env"

  cd "$(WT_FEAT)"
  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "__PWD__:$(WT_FEAT)"
}

@test "remove: uncommitted work is refused up front, without moving you" {
  git worktree add -q -b feat "$(WT_FEAT)" HEAD
  echo wip > "$(WT_FEAT)/untracked.txt"

  cd "$(WT_FEAT)"
  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "has uncommitted changes or untracked files"
  assert_output --partial "gitwt remove feat --force (this permanently discards them)"
  refute_output --partial "returning to main repo"
  assert_output --partial "__PWD__:$(WT_FEAT)"
  assert [ -f "$(WT_FEAT)/untracked.txt" ]
}

@test "remove: when git itself refuses, you're returned to where you were" {
  git worktree add -q -b feat "$(WT_FEAT)" HEAD
  git worktree lock "$(WT_FEAT)"

  cd "$(WT_FEAT)"
  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "locked"
  assert_output --partial "__PWD__:$(WT_FEAT)"
  assert [ -d "$(WT_FEAT)" ]
}

@test "remove: a sibling worktree whose name starts the same doesn't move you" {
  git worktree add -q -b feature/x "$TEST_WORK_DIR/worktrees/myrepo/feature-x" HEAD
  git worktree add -q -b feature/x-2 "$TEST_WORK_DIR/worktrees/myrepo/feature-x-2" HEAD

  cd "$TEST_WORK_DIR/worktrees/myrepo/feature-x-2"
  run "$GITWT_RUNNER" remove feature/x
  assert_success
  refute_output --partial "returning to main repo"
  assert_output --partial "__PWD__:$TEST_WORK_DIR/worktrees/myrepo/feature-x-2"
}

@test "remove: entering through a symlink still moves you out first" {
  git worktree add -q -b feat "$(WT_FEAT)" HEAD
  ln -s "$(WT_FEAT)" "$TEST_WORK_DIR/link"

  cd "$TEST_WORK_DIR/link"
  run "$GITWT_RUNNER" remove feat
  assert_success
  assert_output --partial "returning to main repo"
  assert_output --partial "__PWD__:$TEST_REPO"
}

# -----------------------------------------------------------------------------
# MARK: - docs/behaviour.md, "gitwt remove"
# -----------------------------------------------------------------------------


commit_in() { echo "$2" > "$1/$2"; git -C "$1" add "$2"; git -C "$1" commit -qm "$2"; }

@test "RM-4: initialised submodules block removal, naming --force" {
  git init -q "$TEST_WORK_DIR/sub"
  git -C "$TEST_WORK_DIR/sub" commit -q --allow-empty -m s
  git -c protocol.file.allow=always submodule -q add "$TEST_WORK_DIR/sub" sub
  git commit -qm "add sub"
  git worktree add -q -b feat "$(wt feat)" HEAD
  git -C "$(wt feat)" -c protocol.file.allow=always submodule -q update --init
  run "$GITWT_RUNNER" remove feat
  assert_failure 1
  assert_output --partial "initialised submodules"
  assert_output --partial "gitwt remove feat --force"
  run "$GITWT_RUNNER" remove feat --force
  assert_success
}

@test "RM-6: a locked worktree fails even with --force, naming git worktree unlock" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  git worktree lock "$(wt feat)"
  run "$GITWT_RUNNER" remove feat --force
  assert_failure 1
  assert_output --partial "is locked"
  assert_output --partial "git worktree unlock $(wt feat)"
  assert [ -d "$(wt feat)" ]
}

@test "RM-7 / TGT-2: the main repo by path is refused" {
  run "$GITWT_RUNNER" remove "$TEST_REPO"
  assert_failure 1
  assert_output --partial "the main repo, which can't be removed"
  run "$GITWT_RUNNER" remove .
  assert_failure 1
  assert_output --partial "the main repo, which can't be removed"
}

@test "TGT-2: a worktree's top folder by path, including a detached one" {
  git worktree add -q --detach "$(wt det)" HEAD
  run "$GITWT_RUNNER" remove "$(wt det)"
  assert_success
  assert [ ! -d "$(wt det)" ]
}

@test "TGT-3: a path inside a worktree fails, naming the top folder" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  mkdir "$(wt feat)/src"
  run "$GITWT_RUNNER" remove "$(wt feat)/src"
  assert_failure 1
  assert_output --partial "inside a worktree, not its top folder"
  assert_output --partial "To name the whole worktree: gitwt remove $(wt feat)"
  assert [ -d "$(wt feat)" ]
}

@test "TGT-2: a PATH pasted from gitwt list, ~ quoted or not, from another worktree" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  git worktree add -q -b other "$(wt other)" HEAD
  cd "$(wt other)"
  export HOME="$TEST_WORK_DIR"
  run "$GITWT_RUNNER" ls
  assert_line --regexp '^  feat .* ~/worktrees/myrepo/feat$'
  # Quoted, so gitwt itself reads the ~
  run "$GITWT_RUNNER" remove "~/worktrees/myrepo/feat"
  assert_success
  assert [ ! -d "$(wt feat)" ]
}

@test "TGT-5: a path that isn't a worktree" {
  mkdir "$TEST_WORK_DIR/plain"
  run "$GITWT_RUNNER" remove "$TEST_WORK_DIR/plain"
  assert_failure 1
  assert_output --partial "not a worktree of this repo"
}

@test "RM-9: --branch where nothing would be lost (merged into the main repo's branch)" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  commit_in "$(wt feat)" a.txt
  git merge -q --ff-only feat
  # Run from the worktree itself: where you run it doesn't matter
  cd "$(wt feat)"
  run "$GITWT_RUNNER" remove feat --branch
  assert_success
  assert_output --partial "Branch 'feat' deleted."
  run git -C "$TEST_REPO" show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "RM-9: --branch where every commit is in the upstream" {
  git init -q --bare "$TEST_WORK_DIR/r.git"
  git remote add origin "$TEST_WORK_DIR/r.git"
  git worktree add -q -b feat "$(wt feat)" HEAD
  commit_in "$(wt feat)" a.txt
  git -C "$(wt feat)" push -q -u origin feat
  run "$GITWT_RUNNER" remove feat --branch
  assert_success
  assert_output --partial "Branch 'feat' deleted."
}

@test "RM-10: a gone upstream compares with the main repo's branch" {
  git init -q --bare "$TEST_WORK_DIR/r.git"
  git remote add origin "$TEST_WORK_DIR/r.git"
  git worktree add -q -b feat "$(wt feat)" HEAD
  commit_in "$(wt feat)" a.txt
  git -C "$(wt feat)" push -q -u origin feat
  git push -q origin --delete feat
  git fetch -q --prune origin
  run "$GITWT_RUNNER" remove feat --branch
  assert_failure 1
  assert_output --partial "not in 'main'"
}

@test "RM-10a: --branch --force deletes it, saying how to get it back" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  commit_in "$(wt feat)" a.txt
  local sha
  sha="$(git rev-parse --short feat)"
  run "$GITWT_RUNNER" remove feat --branch --force
  assert_success
  assert_output --partial "with 1 commit(s) not in 'main'"
  assert_output --partial "git branch feat $sha"
  run git show-ref --verify --quiet refs/heads/feat
  assert_failure
}

@test "RM-10b: --branch when the main repo's branch has no commits yet refuses; --force deletes" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  commit_in "$(wt feat)" a.txt
  local sha
  sha="$(git rev-parse --short feat)"
  git switch -q --orphan fresh
  run "$GITWT_RUNNER" remove feat --branch
  assert_failure 1
  assert_output --partial "can't tell whether deleting 'feat' would lose commits"
  assert_output --partial "gitwt remove feat --branch --force"
  assert [ -d "$(wt feat)" ]
  run git show-ref --verify --quiet refs/heads/feat
  assert_success
  run "$GITWT_RUNNER" remove feat --branch --force
  assert_success
  assert_output --partial "without checking its commits against 'fresh'"
  assert_output --partial "git branch feat $sha"
}

@test "RM-11: --branch on a detached worktree fails before removing anything" {
  git worktree add -q --detach "$(wt det)" HEAD
  run "$GITWT_RUNNER" remove "$(wt det)" --branch
  assert_failure 1
  assert_output --partial "no branch to delete"
  assert_output --partial "gitwt remove $(wt det)"
  assert [ -d "$(wt det)" ]
}

@test "RM-12: a stale worktree: remove only its record" {
  git worktree add -q -b gone "$(wt gone)" HEAD
  git worktree add -q -b other "$(wt other)" HEAD
  rm -rf "$(wt gone)" "$(wt other)"
  run "$GITWT_RUNNER" remove gone
  assert_success
  assert_output --partial "folder was gone"
  run git worktree list --porcelain
  refute_output --partial "$(wt gone)"
  assert_output --partial "$(wt other)"
}

@test "RM-12: a stale worktree by its old folder, with --branch" {
  git worktree add -q -b gone "$(wt gone)" HEAD
  rm -rf "$(wt gone)"
  run "$GITWT_RUNNER" remove "$(wt gone)" --branch
  assert_success
  run git show-ref --verify --quiet refs/heads/gone
  assert_failure
}

@test "RM-12: a stale worktree by its old folder, through a symlinked parent" {
  mkdir -p "$TEST_WORK_DIR/real"
  ln -s "$TEST_WORK_DIR/real" "$TEST_WORK_DIR/link"
  git worktree add -q -b gone "$TEST_WORK_DIR/real/gone" HEAD
  rm -rf "$TEST_WORK_DIR/real/gone"
  run "$GITWT_RUNNER" remove "$TEST_WORK_DIR/link/gone"
  assert_success
  assert_output --partial "Removed the record of a worktree whose folder was gone"
  run git worktree list --porcelain
  refute_output --partial "real/gone"
}

@test "RM-13: a locked stale worktree fails as RM-6" {
  git worktree add -q -b gone "$(wt gone)" HEAD
  git worktree lock "$(wt gone)"
  rm -rf "$(wt gone)"
  run "$GITWT_RUNNER" remove gone
  assert_failure 1
  assert_output --partial "git worktree unlock"
}

@test "RM-14: the branch can't be deleted after the worktree was removed" {
  git worktree add -q -b feat "$(wt feat)" HEAD
  touch "$TEST_REPO/.git/refs/heads/feat.lock"
  run "$GITWT_RUNNER" remove feat --branch
  assert_failure 1
  assert_output --partial "Error: worktree removed, but 'feat' was kept"
  assert [ ! -d "$(wt feat)" ]
  rm -f "$TEST_REPO/.git/refs/heads/feat.lock"
}

@test "RM-16: --branch on a branch with no worktree deletes it by the same rules" {
  git branch merged
  git checkout -q -b side
  commit_in "$TEST_REPO" s.txt
  git checkout -q main
  run "$GITWT_RUNNER" remove merged --branch
  assert_success
  assert_output --partial "Branch 'merged' deleted."
  run "$GITWT_RUNNER" remove side --branch
  assert_failure 1
  assert_output --partial "'side' has 1 commit(s) not in 'main'"
  run "$GITWT_RUNNER" remove side --branch --force
  assert_success
  assert_output --partial "git branch side"
}

@test "RM-15: a remote-only branch has nothing to remove" {
  git init -q --bare "$TEST_WORK_DIR/r.git"
  git remote add origin "$TEST_WORK_DIR/r.git"
  git push -q origin main:onlyremote
  git fetch -q origin
  run "$GITWT_RUNNER" remove onlyremote
  assert_failure 1
  assert_output --partial "only on a remote"
  refute_output --partial "gitwt new"
}

@test "RM-17: another worktree inside this one is never deleted with it, even with --force" {
  echo nest/ > .gitignore; git add .gitignore; git commit -qm ignore
  git worktree add -q -b a "$(wt a)" HEAD
  git worktree add -q -b b "$(wt a)/nest/b" HEAD
  echo work > "$(wt a)/nest/b/work.txt"
  run "$GITWT_RUNNER" remove a --force
  assert_failure 1
  assert_output --partial "another worktree is inside this one, and would be deleted with it: $(wt a)/nest/b"
  assert_output --partial "gitwt move $(wt a)/nest/b <new path>"
  assert [ -f "$(wt a)/nest/b/work.txt" ]
}

@test "protect: the --force hint quotes a path with spaces" {
  include_and_new ".env"
  git worktree add -q --detach "$TEST_WORK_DIR/my wt" HEAD
  echo E > "$TEST_WORK_DIR/my wt/.env"
  run "$GITWT_RUNNER" remove "$TEST_WORK_DIR/my wt"
  assert_failure 1
  assert_output --partial "gitwt remove '$TEST_WORK_DIR/my wt' --force"
}

