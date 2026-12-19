# Kanban Board

<!-- Config: Last Task ID: 40 -->
<!-- Format: v3 -->

## ⚙️ Configuration

**Columns**: 📥 Backlog (backlog) | 📝 To Do (todo) | 🚀 In Progress (in-progress) | 👀 In Review (in-review) | ✅ Done (done)

**Categories**: CLI, Shell Integration, Install, Tests, Documentation

**Users**: @ashikahmad (Ashik Uddin Ahmad)

**Priorities**: 🔴 Critical | 🟠 High | 🟡 Medium | 🟢 Low

**Tags**: #bug #feature #refactor #docs #test #history

---

## Tasks

### TASK-001 | Protect ignored files when removing a worktree
**Status**: done  
**Priority**: High  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug #feature  

`gitwt remove` relies on `git worktree remove`, which refuses modified, staged and untracked files but deletes ignored files without warning. A test worktree with an ignored `.env` was removed with exit 0 and the file was gone for good. gitwt also has no `--force` flag of its own, so forcing means dropping to raw git. Since TASK-004, gitwt copies `.env` and similar files into every new worktree, which makes editing them there, and losing the edits on removal, more likely.

**Subtasks**:
- [x] Check the files listed in the main repo's `.worktreeinclude`, using the helper from TASK-004
- [x] Stay quiet when a listed file is an unchanged copy of the main repo's
- [x] Refuse when a listed file was changed in the worktree, naming it and showing how to compare it
- [x] Refuse when a listed file exists only in the worktree, showing the command to copy it out, with a warning if it isn't ignored in the main repo
- [x] Mention other ignored files in one line, without asking; without a `.worktreeinclude`, suggest adding one
- [x] Add `gitwt remove --force`, which skips these checks and discards uncommitted work
- [x] Refuse the main worktree with a clear message (TASK-002)
- [x] Make the failed-removal tip accurate about `--force` (TASK-002)
- [x] Only leave the worktree once removal goes ahead, and return you where you were if it fails (TASK-012)
- [x] Compare whole, physical paths when deciding whether you're inside the worktree (TASK-012)
- [x] Add tests for each case, and update the usage guide and `gitwt help`

**Notes**:
**Design**: `.worktreeinclude` already says which ignored files matter, so the same list decides what's copied into a new worktree and what's checked before deleting one. Being listed doesn't make a file at risk: an unchanged copy loses nothing, because the main repo still has it. gitwt compares only with the main repo, not other worktrees. There are no prompts: a file at risk makes `remove` refuse and say what to do, so it behaves the same with or without a terminal, and gitwt never writes into the main repo. Unlisted ignored files, such as `node_modules/` or `dist/`, are mentioned in one line but never block removal; asking about them would happen on almost every removal and train people to say yes.

**Plan**: revised 2026-11-06. TASK-004 came first and is done. This task also takes in TASK-002 and TASK-012, which change the same lines of `_gitwt_remove`. The data-loss risk stays until this task is done.

**Result**: `gitwt remove` now refuses when it would lose a file listed in the main repo's `.worktreeinclude`: one changed in the worktree gets a `diff` command, one that exists only there gets a `cp` command, with a warning if the main repo doesn't ignore it. Unchanged copies are removed quietly, and other ignored files are named in one line. It also refuses uncommitted work up front, before moving you anywhere, and refuses the main repo's own branch. `--force` skips the checks. You're moved out of the worktree only once removal goes ahead, and returned if git still refuses (for example, a locked worktree). No prompts, so scripts and terminals behave the same. Added 14 tests; 12 fail against the old code, and the other 2 guard cases the old code already handled. Full suite 101/101 on bash 5.2, and the main cases were run by hand under zsh.

**Modified files**:
- gitwt.sh
- test/remove.bats
- docs/usage.md
- README.md

### TASK-002 | Make the failed-removal tip accurate about --force
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

When removal fails, gitwt.sh:244 suggests `git worktree remove --force` whatever the cause, and does not say that it permanently discards the uncommitted work git was protecting. The main worktree gets the same tip, although `--force` cannot remove it.

**Subtasks**:
- [x] Say that `--force` discards uncommitted work
- [x] Only suggest `--force` when it applies

**Notes**:
**Plan**: done as part of TASK-001, which adds `gitwt remove --force` and rewrites this tip.

### TASK-003 | Add gitwt move to relocate or rename a worktree
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #feature  

gitwt has no move or rename command. `git branch -m` works and `gitwt sw` still finds the branch, but the folder keeps the old name (`feature/new` stays in `feature-old`). `git worktree move` works and gitwt picks up the new path, but it has to be run by hand. Git cannot move the main worktree or one containing submodules.

**Subtasks**:
- [x] Decide the interface: `gitwt move <branch> [<new-path>]`, alias `mv`
- [x] Keep the folder name in step with a renamed branch
- [x] Give a clear error for the main worktree and submodule cases
- [x] Explain the other cases git refuses: destination exists, locked worktree, another drive
- [x] Create missing parent folders, since git doesn't
- [x] Move your shell to the new path if you're inside the worktree
- [x] Print one generic note after moving about things that saved the old full path
- [x] Add tests, zsh completion and docs

**Notes**:
**Findings** (git 2.43, 2026-11-06): `git worktree move` renames the folder in one step, so staged, modified, untracked and ignored files, `.env` included, all arrive as they were, and `git status` reads the same afterwards. It needs no `--force` for a dirty worktree. A failed move changes nothing: moving to another filesystem fails with "Invalid cross-device link" and leaves the worktree in place and registered. git also refuses a locked worktree (unless `-f -f`), the main worktree, worktrees with submodules, an existing destination, and a destination whose parent folder doesn't exist.

**Design**: nothing is deleted, so the `.worktreeinclude` checks from TASK-001 aren't needed, and the setup script isn't rerun. What can break is anything that saved the worktree's full path: in testing, an absolute symlink broke and a relative one didn't; virtualenvs, some build caches and tool settings do the same, and running programs keep the old path. Rather than detect specific tools, which would miss the rest and suggest the list is complete, gitwt prints one generic note after every move:

```text
Files are unchanged. Anything that saved the old full path may need recreating or
restarting: virtualenvs, build caches, absolute symlinks, or programs still running there.
```

The usage guide explains it in more detail.

**Result**: `gitwt move <branch> [<new-path>]` (alias `mv`). Without a path it moves the worktree to where `gitwt.path` puts the branch, so `git branch -m` followed by `gitwt move <new-name>` keeps the folder in step. A given path that's an existing folder or ends in `/` means "into it", like `mv`. Missing parent folders are created, and removed again if the move fails. If you're inside, you move with it to the same subfolder. Refused up front with nothing changed: the main repo, an existing destination (naming the branch or repo that has it, for the default path), a destination inside the worktree, a locked worktree (with the unlock command), and another drive. Submodules get git's refusal plus a tip. The generic note prints after every move. No `--force`: a lock is deliberate, so unlocking explicitly is clearer than overriding it. Added 27 tests; full suite 128/128 on bash 5.2, and renaming plus moving from inside were run by hand under zsh, along with completion.

**Modified files**:
- gitwt.sh
- _gitwt
- test/move.bats
- docs/usage.md
- README.md

**Review**: an independent review of PR #7 found three bugs, all fixed with tests: folders left behind when creating the parent folders failed partway; a false "already at" under zsh for a worktree path containing a backslash (`_gitwt_find_path` printed with zsh's `echo`); and a locked worktree with a backslash in its path not detected (`awk -v`). It also found message and docs gaps, now fixed: "into itself" through a symlink is refused by gitwt, a symlinked folder is documented as the destination itself, the different-drive and submodule tips print a `git worktree add` command instead of suggesting `gitwt new`, the current location written out says "already at", a file on the path gets a clear error, and completion no longer offers the main repo's branch or folders past the second argument.

### TASK-004 | Automate new worktree setup with .worktreeinclude and a post-create hook
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-05  
**Finished**: 2026-11-06  
**Tags**: #feature  

gitwt has no setup step, so ignored files and project setup must be redone by hand in every new worktree. Git's `post-checkout` hook does fire on `gitwt new`, but it also fires on ordinary checkouts, and hooks in `.git/hooks` are not versioned or shared. Similar tools combine a list of ignored files to copy with post-create commands; `.worktreeinclude` is used by Claude Code, wt-cli and PostHog Code.

**Subtasks**:
- [x] Put reading `.worktreeinclude` in a helper that TASK-001 can reuse
- [x] Copy files listed in `.worktreeinclude` (gitignore syntax) into new worktrees
- [x] Run an optional post-create script from the repo
- [x] Require approval or opt-in before running a repo-supplied script
- [x] Add tests and docs

**Notes**:
**Result**: `gitwt new` copies ignored files listed in the main repo's `.worktreeinclude` into the new worktree without overwriting anything, then runs `.gitwt/post-create` inside it. The script runs only once that exact version is approved; the approval is stored as a hash in `gitwt.postCreateApproved` in the repo's local git config. Without a terminal, an unapproved script is skipped with a note. `git config gitwt.postCreate <path>` (repo or global) runs that script instead, so a script people also run by hand, like `scripts/setup.sh`, can be used; only one script runs, an empty value turns setup off, and a configured script that is missing, not executable or outside the repo warns and returns 1 without falling back. A failing script or a file that cannot be copied gives a warning, keeps the worktree, still moves you into it, and returns 1. Added 22 tests; full suite 42/42 under bash 3.2 before the copy-failure fix and `gitwt.postCreate`, and 51/51 under bash 5.2 after them. Copying and the approval prompt were also run by hand under zsh and bash.

**Modified files**:
- gitwt.sh
- README.md
- test/setup.bats

**Plan**: separate work that comes first, followed by TASK-001. The removal check itself belongs to TASK-001, not this task.

**Shared with TASK-001**: the code that reads `.worktreeinclude` is one helper, `_gitwt_included_files <dir>`, because TASK-001 uses the same list to decide which ignored files to protect on removal. Files copied in by this task are the ones it compares with the main repo's copy, so keep the copy step predictable.

### TASK-005 | Fix infinite loop when --from has no value
**Status**: done  
**Priority**: High  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-05  
**Finished**: 2026-11-06  
**Tags**: #bug  

`gitwt new foo --from` and `gitwt new --from` never finish, because `shift 2` fails without shifting (gitwt.sh:88). bash hangs silently; zsh prints `shift count must be <= $#` repeatedly (36 MB in 5 seconds). `--from=` does not hang.

**Notes**:
**Result**: `--from` with a missing, empty or flag-like value now prints an error and usage and returns 1 before creating anything. `--from=<base>` is normalised into the same check. Added 5 tests; full suite 34/34 under bash, and the error cases were also run by hand under zsh.

**Modified files**:
- gitwt.sh
- test/new.bats

### TASK-006 | Warn when a branch already exists only on the remote
**Status**: done  
**Priority**: High  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

With a fetched `origin/feature/x` and no local branch, `gitwt new feature/x` creates a new branch from the current one, with no upstream and no warning, so the remote work is missing. Raw `git worktree add <path> feature/x` tracks the remote branch instead.

**Notes**:
**Result**: `gitwt new x` now uses the one known remote branch named `x`, tracking it (NEW-7). On several remotes, `checkout.defaultRemote` picks one, or it fails and lists a command for each (NEW-8, NEW-9). `gitwt new origin/x` creates your local `x` from it, or fast-forwards an existing one, and fails rather than lose commits (NEW-11 to NEW-20). Done as part of rewriting every command to `docs/behaviour.md` for 0.3.0, which replaces draft PR #13.

### TASK-007 | Reject unknown flags, extra arguments and unknown commands
**Status**: done  
**Priority**: High  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

Argument parsing lets the last positional win and treats unknown flags as branch names. `gitwt remove a b` removes only b. `gitwt new foo --frm develop` targets `develop` and drops `foo`. `gitwt remove --force a` removes a without forcing or complaining. `gitwt nwe foo` prints help and returns 0 (gitwt.sh:16), so typos in scripts pass silently.

**Notes**:
**Result**: Unknown options and extra arguments fail with the command's usage (ALL-1, ALL-2), as does an option with no value (ALL-3). An unknown command fails, suggesting the closest one (ALL-9). `-h` or `--help` after any command prints its usage (ALL-7). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-008 | Fix install.sh reporting success when nothing was wired up
**Status**: done  
**Priority**: High  
**Category**: Install  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

With no `.zshrc`, `.bashrc` or `.zprofile`, install.sh prints `not found — skipping` for each file, then `==> Done!`, returns 0 and says to `source ~/.zshrc`, which does not exist. A new shell cannot find `gitwt`. The Darwin fallback helps only when `.zprofile` already exists, and the `.bash_profile` fallback named in the comment is not implemented.

**Notes**:
**Plan**: done as part of TASK-036, the one-line install, where a home with no shell config files is common.

### TASK-009 | Stop new branches tracking their base after --fetch
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

When `--fetch` branches from the remote-tracking ref (behind case, or diverged choice 1), git sets the new branch's upstream to `origin/<base>`. It prints this, but gitwt adds no explanation. `gitwt list` and `git status` then compare against the base, `git pull` pulls the base's commits, and `git push` fails with an upstream mismatch. The up-to-date, ahead-only and diverged choice 2 cases set no upstream, so behaviour is inconsistent. Tested with default `branch.autoSetupMerge`.

**Notes**:
**Result**: A new branch never gets an upstream, with or without `--fetch` (NEW-25, NEW-28, NEW-33). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-010 | Accept remote refs, tags and SHAs in --from
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #feature  

`--from` accepts only local branches (gitwt.sh:133): `origin/main`, a tag and a SHA are all rejected. `gitwt new x --from develop --fetch` fails before fetching when develop exists only on the remote, so the "does it all in one shot" claim at README.md:22 holds only when local develop exists.

**Notes**:
**Result**: `--from` takes a local branch, `<remote>/<branch>`, a tag or a commit (NEW-28 to NEW-31a). With `--fetch`, a remote branch's remote is fetched too, and a tag is fetched by name (NEW-36, NEW-37, NEW-43). `--from b --fetch` with `b` only on a remote fails before fetching, naming `--from <remote>/b` (NEW-38). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-011 | Use the configured upstream name in --fetch
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

`--fetch` assumes the upstream has the same name as the local base (gitwt.sh:149-152). When `dev` tracks `origin/develop`, it fails with `couldn't find remote ref dev`. If an `origin/dev` also exists, it branches from that and ignores the real upstream, returning 0.

**Notes**:
**Result**: `--fetch` fetches the remote a branch really tracks, whatever its name there, and fast-forwards the branch to it (NEW-4, NEW-41). A new branch starts from its base's upstream as just fetched (NEW-33 to NEW-35). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-012 | Fix current-directory handling in gitwt remove
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

Three related problems around gitwt.sh:237-243. The check is a plain string prefix, so from `feature-x-2`, removing `feature/x` wrongly moves the shell to the main repo (the right worktree is still removed). The cd happens before removal, so a failed removal still leaves you in the main repo. Entering a worktree through a symlink defeats the check, so it is deleted around you and the shell is left in a missing directory; this does not happen if you got there via `gitwt new`.

**Subtasks**:
- [x] Compare whole path components
- [x] Only leave the worktree once removal can go ahead
- [x] Compare physical paths

**Notes**:
**Plan**: done as part of TASK-001, which adds new ways for removal to be refused; with the cd still happening first, each refusal would leave you in the main repo.

### TASK-013 | Report gitwt remove --branch failures correctly
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

When the branch delete fails, the function still returns 0 and always blames unmerged commits (gitwt.sh:250-254). A branch used by another worktree and a stale ref lock both produce the wrong tip with status 0. test/remove.bats:37 checks the tip but not the status.

**Notes**:
**Result**: If git can't delete the branch after the worktree was removed, gitwt exits 1 with git's reason (RM-14). Before removing anything, `--branch` refuses when commits would be lost, naming how many and what they're compared with; `--force` deletes anyway and prints how to get the branch back (RM-10, RM-10a, RM-10b). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-014 | Stop zsh startup error when compinit has not run
**Status**: done  
**Priority**: Medium  
**Category**: Shell Integration  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

Without compinit, sourcing `_gitwt` fails with `command not found: compdef` (_gitwt:96). install.sh adds the source line without checking, so a `.zshrc` without compinit prints the error at every shell start. `gitwt` itself still loads, and a `.zshrc` that runs compinit earlier is unaffected.

**Notes**:
**Plan**: done as part of TASK-036, the one-line install.

### TASK-015 | Test under zsh, cover --fetch and add CI
**Status**: backlog  
**Priority**: Medium  
**Category**: Tests  
**Created**: 2026-11-05  
**Tags**: #test  

The suite runs only under bash (test/run_gitwt.sh), although zsh is the primary shell. No test mentions zsh or `--fetch`, and the repo has no CI config. A manual zsh smoke test of new, sw, list and remove found no zsh-only breakage, but nothing guards that. All 29 existing tests pass with submodules initialised.

**Notes**:
**Decision** (2026-11-06): bash 3.2, the version macOS ships as `/bin/bash`, isn't tested or officially supported. Supported and tested: zsh 5.9 and bash 5.2. The README and usage guide say so. The suite was run under bash 3.2 by hand up to the first versions of #2 and #3; changes since then weren't.

**Progress** (2026-12-12): the suite runs under zsh too (`GITWT_TEST_SHELL=zsh ./run_tests.sh`), `--fetch` has tests for every spec case, and the installer tests run on macOS as well as Linux. 387 tests, all passing in bash 5.3 and zsh 5.9 on macOS (2 skip there: `sh` is bash, and there's no `/dev/shm`). CI is still to do.

### TASK-016 | Make the test suite easy to run from a fresh clone
**Status**: backlog  
**Priority**: Medium  
**Category**: Tests  
**Created**: 2026-11-05  
**Tags**: #test #docs  

Without `--recurse-submodules`, `test/libs/*` is empty and run_tests.sh fails with `No such file or directory`. The README never mentions tests, submodules or bats. run_tests.sh also uses a relative `test/` path, so it fails when run from another directory.

### TASK-017 | Correct out-of-date README claims
**Status**: done  
**Priority**: Medium  
**Category**: Documentation  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #docs  

**Subtasks**:
- [x] README.md:41: replace the `your-username` clone URL with `ashikahmad`
- [x] README.md:207: change "Git 2.5+" to 2.18+, since `git worktree list --porcelain` needs 2.7 and `git worktree remove` needs 2.17
- [x] README.md:131: show `✓ clean` instead of `clean`
- [x] README.md:31: describe all four `list` columns, not just branch and path
- [x] README.md:19: reword "no sibling folders", since `../worktrees` is one sibling folder; "outside your repo" is accurate

**Notes**:
**Result**: done as part of TASK-024's README rewrite. The minimum is 2.18, not 2.17: `gitwt.path` reads its value with `git config --type=path`, which arrived in git 2.18. The `list` example and column descriptions moved to the usage guide.

**Modified files**:
- README.md
- docs/usage.md

### TASK-018 | Explain worktree path collisions
**Status**: done  
**Priority**: Low  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-05  
**Finished**: 2026-11-06  
**Tags**: #bug  

`feature/a-b`, `feature-a/b`, `feature/a/b` and `feature-a-b` can coexist in git but all map to the slug `feature-a-b`. The second `gitwt new` fails with `worktree path already exists` and a `gitwt list` tip, without naming the collision or the branch that owns the path.

**Notes**:
**Result**: the error now says what is using the folder: a branch, a detached worktree, a checkout of another repo, or something that isn't a worktree. Each case gets its own tip. Done together with TASK-023, which makes these clashes easier to hit.

**Modified files**:
- gitwt.sh
- README.md
- test/path_config.bats

### TASK-019 | Fix gitwt list alignment and bare repo display
**Status**: done  
**Priority**: Low  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

Under bash 3.2, printf pads by bytes, so `✓`, `·` and `─` misalign rows (PATH starts at column 93-99; always 99 under zsh in a UTF-8 locale, while `LC_ALL=C` zsh misaligns too). Both shells shift when CHANGES exceeds 30 characters. A bare repo's entry shows as `(detached:)` with `✓ clean`. Newer bash versions were not tested.

**Notes**:
**Result**: done with TASK-033. Columns now size to their contents, so a long CHANGES value no longer shifts PATH. Padding counts characters rather than bytes, so `✓`, `·` and `─` line up in bash as well as zsh, in any UTF-8 locale; with `LC_ALL=C` a shell can't count them as characters, so rows with `✓` can still be off by 2 there. A bare repo shows as `(bare)` with `-` for SYNC and CHANGES, and no `git status` is run for it. bash 5.2 and zsh 5.9 were checked; bash 3.2 isn't supported (see TASK-015).

### TASK-020 | Let switch and remove target detached worktrees
**Status**: done  
**Priority**: Low  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #feature  

`gitwt list` shows `(detached:8054df3)`, but `switch` and `remove` look up by branch only. The label, short SHA, full SHA and path all give `no worktree found for branch`.

**Notes**:
**Result**: `remove` and `move` take a detached worktree by its path (TGT-2). The `(detached:abc1234)` label from `gitwt list` fails, printing the path to use (TGT-11). `switch` takes a branch only, and prints the `cd` command for a folder (TGT-4, SW-2). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-021 | Give a clear error outside a git repo
**Status**: done  
**Priority**: Low  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-08  
**Finished**: 2026-12-12  
**Tags**: #bug  

The check at gitwt.sh:33 never fires because the pipeline's status is awk's. Outside a repo, git's `not a git repository` prints first, then gitwt adds a misleading line: `could not determine current branch (are you in detached HEAD state?)`, or `base branch 'x' does not exist locally` with `--from x`. `gitwt list` already handles this correctly.

**Notes**:
**Result**: Outside a git repo, every command except `help` and `version` fails with `not inside a git repo`, and nothing else (ALL-10). Part of the 0.3.0 rewrite to `docs/behaviour.md`.

### TASK-022 | Make install.sh handle earlier installs correctly
**Status**: done  
**Priority**: Medium  
**Category**: Install  
**Created**: 2026-11-05  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #bug  

Reinstalling over the installer's own earlier install works: files are updated and no lines are duplicated. Other kinds of earlier install go wrong. Tested in throwaway home directories.

Run from a clone in `~/.config/gitwt`, or with installed files symlinked to a repo, `cp` fails with `are identical (not copied)`. `set -e` then stops the script at install.sh:50 with exit 1, before any shell config lines are added. Read-only installed files stop it at the same point with `Permission denied`.

`append_if_missing` searches for one exact line (install.sh:28). `source "$HOME/.config/gitwt/gitwt.sh"` and `source ~/.config/gitwt/gitwt.sh`, the forms the README and `gitwt help` tell people to use, are not recognised, so a second set of source lines is added and gitwt loads twice. A commented-out line is treated as installed, so gitwt stays disabled while the installer reports `Already present` and `Done!`.

**Subtasks**:
- [x] Skip the copy when source and destination are the same file
- [x] Still wire up shell config when the copy is skipped
- [x] Recognise any active line that sources gitwt, whatever form its path takes
- [x] Ignore commented-out lines when checking
- [x] Report clearly what was updated, added or left alone
- [x] Add tests for these reinstall cases

**Notes**:
**Related**: TASK-008 covers a home with no shell config files. TASK-014 covers the `compdef` error from the source line.

**Also noted, not in scope yet**: the installer's reinstall output shows no versions, and every version reports `0.1.0`. Source lines use an absolute home path rather than `$HOME`. There is no uninstall.

**Plan**: done as part of TASK-036, the one-line install, which makes reinstalls over other kinds of install more common.

### TASK-023 | Let users configure the worktree path
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-05  
**Started**: 2026-11-05  
**Finished**: 2026-11-06  
**Tags**: #feature  

New worktrees always went to `../worktrees/<repo>/<slug>`. The `gitwt.path` git config now takes a template with `{repo}`, `{slug}` and `{branch}`, and the old location stays the default.

**Subtasks**:
- [x] Resolve the template in `_gitwt_generate_path`
- [x] Reject templates with no `{slug}` or `{branch}`, unknown placeholders, and shell variables such as `$HOME`
- [x] Note when a worktree inside the repo isn't ignored
- [x] Keep the developer's own git config out of the tests
- [x] Add tests and update the README and `gitwt help`

**Notes**:
**Design**: git config rather than a dotfile or env var. It needs no parser, gives repo-over-global precedence and `includeIf`, and a cloned repo can't set it, so a repo can't choose where worktrees go on someone's machine.

**Result**: `gitwt new` builds the path from `gitwt.path` and rejects templates it can't use before creating anything. `switch`, `remove` and `list` needed no changes, because they read registered paths from git.

**Modified files**:
- gitwt.sh
- README.md
- test/path_config.bats
- test/test_helper.bash

**Related**: TASK-003 covers moving existing worktrees. TASK-018 explains path collisions, which custom templates make easier to hit.

### TASK-024 | Write a usage guide and trim the README
**Status**: done  
**Priority**: Medium  
**Category**: Documentation  
**Created**: 2026-11-06  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #docs  

Each feature PR documents itself in the README, so after TASK-004 and TASK-023 the README has grown one section at a time. Nothing covers how features combine, and the `gitwt.*` settings are documented in different places. A separate, to-the-point guide keeps the README short.

**Subtasks**:
- [x] Write `docs/usage.md`, one section per command and feature: what it does, exact commands, and what happens on failure
- [x] Add one reference table of all `gitwt.*` settings (`gitwt.path`, `gitwt.postCreate`, `gitwt.postCreateApproved`): purpose, repo or global, default
- [x] Explain how custom paths, `.worktreeinclude` and the setup script work together, including worktrees inside the repo and symlinked paths (`GITWT_WORKTREE` holds the symlink path)
- [x] Add troubleshooting built from the actual messages, such as "not approved", "doesn't exist in the new worktree" and "could not copy"
- [x] Trim the README to an overview and quick start that link to the guide
- [x] Check that `gitwt help` matches the guide

**Notes**:
**Plan**: start after PR #3 (TASK-023, TASK-018) is merged into `dev`. If TASK-001 is close, wait for it too, since it changes what `gitwt remove` does with ignored files. Fold in or coordinate with TASK-017, which fixes specific README claims.

**Result**: `docs/usage.md` covers install, every command and flag, where worktrees go, new worktree setup, how they combine, a settings table, use in scripts, zsh completion, troubleshooting from the actual messages, and known limitations linked to board tasks. The README is now an overview, install, quick start and a link to the guide (306 lines down to about 100). `gitwt help` matched the guide and now links to it. The README quick start was run under zsh, and every relative link and anchor resolves. TASK-017's fixes are folded in, since they were on the same lines.

**Modified files**:
- docs/usage.md (new)
- README.md
- gitwt.sh (help text only)

### TASK-033 | Make gitwt ls fast by default, with the expensive columns behind a flag
**Status**: done  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-06  
**Started**: 2026-11-06  
**Finished**: 2026-11-06  
**Tags**: #feature  

`gitwt ls` was rich but slow with many worktrees or large ones. For each worktree it ran `git rev-list --count` twice (SYNC) and `git status --porcelain` (CHANGES), which reads every file in the worktree. Its fixed-width columns also misaligned (TASK-019).

**Subtasks**:
- [x] Decide the interface: `gitwt ls` instant by default, `-l` / `--long` adds CHANGES, `-s` / `--short` is a bare list for scripts
- [x] Default: branch, ahead/behind, last commit age, path, locked marker, from three git commands in total
- [x] `-l`: the same plus CHANGES, one `git status` per worktree, 8 at a time
- [x] `-s`: branch and path from one git command, no header
- [x] Time all three on a repo with many worktrees
- [x] Fix the issues from the independent review of PR #9
- [x] Add tests, zsh completion, help text and docs

**Notes**:
**Design**: what people usually want from `ls` is what exists and where to go, so the default reads only git's records: `git worktree list` (branch, path, detached, stale, bare, locked, commit), `git for-each-ref` with `%(upstream:track)` (ahead/behind for every branch at once, against the last fetch), and `git log --no-walk` (every worktree's last commit at once). Counting changes is the one thing that has to read every file, so it moved behind `-l`. `-s` stays as a bare list for scripts and for the `sw` picker (TASK-035). This changes what plain `gitwt ls` shows: CHANGES now needs `-l`.

**Implementation**: rows use the unit separator (`\037`) between fields, so paths with tabs work. Lookups use associative arrays, since matching patterns against one long string was slow in zsh (about 60 ms for 26 rows). `-l` runs `git status --porcelain=v2 --branch` through `xargs -0 -P 8`; each run counts in `sh` and prints one short line tagged with its row, so there are no temp files, the cap is exact, and a failed status (no `# branch.oid` line) shows `?`. It's read with `$(...)` rather than `< <(...)`, because in interactive zsh a process substitution doesn't get Ctrl-C and the runs carried on in the background. Conflicts get their own count. Padding counts characters, so `✓` and `·` line up in bash too.

**Review of PR #9** (independent, before this rework): a tab in a path broke its row; Ctrl-C left a temp folder; the 8-at-a-time cap could be exceeded when the 8th row was stale or bare; an unusable `$TMPDIR` broke `ls`; conflicts were counted as staged; a failed status showed `✓ clean`; the `-s` docs example had the wrong spacing. All fixed, each with a test. **Second review** (independent, of the reworked version): SYNC showed `-` for a branch with a tag of the same name (`refname:short` gives `heads/<name>`; now `refname:lstrip=2`); with `pipefail` on, `ls -l` printed nothing when the last worktree was stale or bare (the loop ended in a failed `&&`; now an `if`, and failures are no longer treated as Ctrl-C); one commit git couldn't find, or a SHA-256 branch with no commits, blanked LAST COMMIT on every row (now `--ignore-missing`, and any all-zero ID is skipped); the guide's completion line missed `-l`. All fixed with tests that fail on the reviewed code. Also, as decided: ahead/behind is looked up only for the worktrees' branches, so a repo with many other branches stays fast. The UTF-8 limit on alignment and the newline-in-path limit (needs git 2.36's `-z`) are documented.

Not fixed: zsh's `warn_nested_var` warns once per row, since the helpers set the caller's variables (rare option); the suite runs under bash only (TASK-015).

**Result**: on a repo with 26 worktrees of 3,000 files each, on 4 cores, bash 5.2 and zsh 5.9: `gitwt ls` 23–26 ms (was 280–360 ms with CHANGES), `gitwt ls -l` 92–103 ms, `gitwt ls -s` 13–17 ms. Tests check the git command counts (3 for the default, 3 plus one per worktree for `-l`, 1 for `-s`), at most 8 status runs at once (the test fails with the cap raised to 20), order past the batch of 8, tab paths, conflicts, failed status, locked, bare and an unusable `TMPDIR`. The list tests pass with `sh` as dash and as bash. Full suite 155/155. Ctrl-C during `-l` was checked in interactive zsh and bash: prompt back, no processes left.

**Related**: TASK-019 (alignment, bare repo) is done with this. TASK-035 will use the `-s` list.

**Modified files**:
- gitwt.sh
- _gitwt
- test/list.bats
- docs/usage.md
- README.md
- site/index.html

### TASK-034 | Publish a website with a landing page and the usage guide
**Status**: done  
**Priority**: Medium  
**Category**: Documentation  
**Created**: 2026-11-06  
**Started**: 2026-11-06  
**Finished**: 2026-12-13  
**Tags**: #docs  

gitwt has no website. The README and usage guide are only readable on GitHub.

**Subtasks**:
- [x] A single-page landing at `/gitwt/`, written by hand, with real terminal output from gitwt
- [x] The usage guide at `/gitwt/docs/` with Just the Docs, copied in from `docs/usage.md` at build time so it has one source
- [x] Catppuccin Latte in light mode and Frappé in dark, following the system, with a green accent
- [x] A GitHub Actions workflow that builds and deploys from `main`
- [x] Set Settings → Pages → Source to "GitHub Actions" (repo owner)
- [x] Release `dev` to `main`, then check the live site
- [x] Link the site from the README and `gitwt help` once it's live
- [x] Docs sidebar lists the guide's own sections: one page per section, commands as child pages, old one-page links forwarded, links checked at every deploy

**Notes**:
**Design**: the site is built from `main`, so it documents what people get when they install. `site/prepare.sh` copies `docs/usage.md`, `icon.svg` and the small icon into the site and fixes the guide's link to the README. The landing page is separate copy, so update it with the README when a feature is added. Colours come from the Catppuccin palette, except the light-mode green: Latte's `#40a02b` is only 2.96:1 on its background, so links and buttons use `#307820`, darkened from it to 4.8:1. Frappé's green `#a6d189` is used as is.

**Result**: built locally with Jekyll 4.4 and Just the Docs 0.10.1, and checked in Chromium at desktop and phone widths in both modes: links between the pages work, search works, nothing scrolls sideways. The workflow's steps were also run from a clean copy with the frozen `Gemfile.lock`. The workflow itself hasn't run on GitHub yet.

**Modified files**:
- site/ (new)
- .github/workflows/pages.yml (new)
**Checked live** (2026-12-13, after v0.3.0): the Pages deploy from `main` succeeded; `/`, `/docs/`, `/docs/install/` and `/playground/` load, and `/docs/install/` has the `#whats-supported` anchor that gitwt's and the installer's bash 3.2 messages link to.

### TASK-035 | Pick a worktree to switch to with gitwt sw and no branch name
**Status**: backlog  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-06  
**Tags**: #feature  

Switching needs the branch name typed out. `gitwt sw` with no branch only prints a usage error, so it's free to become a picker.

**Subtasks**:
- [ ] With fzf installed, open it: type to filter, arrows to move, Enter to switch, Esc to cancel
- [ ] Without fzf, show a numbered menu and read a number
- [ ] Mark the worktree you're in, and leave out stale entries
- [ ] Build the list from the single `git worktree list` call that `ls -s` uses (TASK-033), so it opens instantly
- [ ] Without a terminal, stay an error instead of waiting for input
- [ ] Let people turn fzf off, e.g. a `gitwt.picker` setting
- [ ] Add tests, help text and docs, including the zsh tip below

**Notes**:
**Design**: fzf is optional; gitwt never requires it. Numbers in `ls -s` with `gitwt sw 2` were considered and rejected: numbers shift when worktrees come and go, and a branch can be named `2`.

**Already possible without code**: with `zstyle ':completion:*' menu select` in `~/.zshrc`, `gitwt sw <TAB>` lets you pick a branch with the arrow keys. Worth a tip in the guide either way.

**Later**: an opt-in keyboard shortcut, such as Ctrl-G, that opens the picker from anywhere.

**Related**: TASK-033 (`ls -s`), TASK-020 (switching to detached worktrees).

### TASK-036 | Install with one command, without cloning
**Status**: done  
**Priority**: High  
**Category**: Install  
**Created**: 2026-11-06  
**Started**: 2026-11-06  
**Finished**: 2026-12-13  
**Tags**: #feature  

`install.sh` copies `gitwt.sh` and `_gitwt` from the folder it's in, so installing needs a clone. Piped from the web it fails on the first copy.

**Subtasks**:
- [x] `curl -fsSL https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh | bash` downloads the files when they aren't next to the script
- [x] Download from a version tag (`v<version>`), not `main`, so a version always installs the same files; `GITWT_REF` overrides it
- [x] Use curl, or wget if there's no curl; check what's downloaded is gitwt before installing it
- [x] Bump the version to 0.2.0, kept the same in `gitwt.sh` and `install.sh`
- [x] Fix the installer bugs in TASK-008, TASK-014 and TASK-022
- [x] Show the one-liner on the website's landing page, Homebrew-style, and in the README, guide and `gitwt help`
- [x] Add tests, without network access
- [x] At release: tag `v0.2.0`, then check the one-liner works
- [x] At release: open the link in gitwt's and the installer's bash 3.2 messages (the site's guide, `#whats-supported`), and the guide's links to Homebrew's bash and Apple's zsh page (not reachable from the cloud session)

**Notes**:
**Design**: running the same command again updates gitwt. Running `install.sh` from a clone works as before. The docs also show downloading `install.sh`, reading it, then running it, for people who'd rather not pipe a script into a shell. A Homebrew formula was considered and left for later: it needs a separate tap repository and people would still add the `source` lines themselves.

**Result**: `install.sh` installs from a clone as before, or, piped through bash, downloads `gitwt.sh` and `_gitwt` from `v<version>` (override with `GITWT_REF`) with curl or wget, checks they're gitwt (an error page or a failed download installs nothing), and replaces files by copying beside them and renaming, so read-only files are replaced too. Shell config: it wires up whichever of `~/.zshrc` (respecting `ZDOTDIR`) and `~/.bashrc` exist; with neither, it creates one for the login shell, or fails with the line to add for other shells (TASK-008). It recognises an existing active source line written any way and ignores commented-out ones, and a clone at `~/.config/gitwt` or symlinked files are left as is (TASK-022). `_gitwt` skips `compdef` quietly when compinit hasn't run (TASK-014). The version is 0.2.0 in both files, and a test keeps them equal. The landing page now leads with the one-liner and a copy button, Homebrew-style; the README, guide and `gitwt help` show it too.

Tests: 18 in `test/install.bats`, with a fake curl serving the repo's own files, run from an unrelated folder; 17 fail against the old installer, and the read-only test is skipped as root (checked by hand as a non-root user: the old installer fails with "Permission denied", the new one replaces the files). Full suite 173/173.

**Modified files**:
- install.sh
- _gitwt
- gitwt.sh (version and help text)
- test/install.bats (new)
- README.md
- docs/usage.md
- site/index.html

**Reviews**: two independent reviews of PR #10, each finding fixed with a test that fails on the reviewed code. The first: a zsh user with only `.bashrc` got no zsh setup; a created `.zshrc` lacked `compinit`; links to another copy were overwritten; the existing-line check matched too much and too little; a cut-short download could exit 0 half done; plus nits and docs. The second: old `.zprofile` lines counted though completion never turned on; macOS bash login shells don't read `.bashrc`; piped, `BASH_SOURCE` can be `main`, so local files were installed unchecked; sourcing from zsh closed the shell; a dangling link broke the install; `.zshenv` output leaked into `ZDOTDIR`; quoted text passed for source lines; a deferred `compinit` lost completion (`_gitwt` now registers at the next prompt). Also: a clear warning when the login shell is bash 3.2, and a "What's supported" table in the guide, README and site. Install tests: 52; full suite 207/207.
**Checked live** (2026-12-13): the one-liner installs v0.3.0 from its tag, fresh and over 0.2.0, with files identical to the tag. The bash 3.2 messages now link `/docs/install/#whats-supported`, which exists on the live site; the guide's links to Homebrew's bash formula and Apple's zsh page open.

### TASK-037 | Add bash tab-completion, if people ask for it
**Status**: backlog  
**Priority**: Low  
**Category**: Shell Integration  
**Created**: 2026-11-06  
**Tags**: #feature  

Tab-completion is zsh only. Whether to build it for bash is decided by 👍 votes on [issue #11](https://github.com/ashikahmad/gitwt/issues/11), linked from the guide's support table and completion section and from the site.

**Subtasks**:
- [ ] Complete subcommands, flags, worktree branches (`sw`, `remove`, `move`) and branches for `new` and `--from`, with `complete -F`
- [ ] Have the installer add it to `~/.bashrc`
- [ ] Add tests and docs; update the support table

**Notes**:
**Design**: a GitHub issue with 👍 reactions measures demand; comments are for use cases. The `vote` label marks issues like this, so later "not yet" features can use the same pattern. Low counts early on mean "too early to tell", not "nobody needs it".

### TASK-038 | Add an uninstaller
**Status**: backlog  
**Priority**: Low  
**Category**: Install  
**Created**: 2026-11-06  
**Tags**: #feature  

There's no way to uninstall except by hand (the guide's Uninstall section): delete `~/.config/gitwt` and the lines the installer added to shell config files.

**Subtasks**:
- [ ] `install.sh --uninstall` (also through the one-liner, e.g. `… | bash -s -- --uninstall`) deletes `~/.config/gitwt`
- [ ] Remove exactly the lines the installer added (each follows a `# gitwt — git worktree helper` comment) from `.zshrc`, `.bashrc` and the bash login file; leave lines the user wrote, and say which
- [ ] Show what it will change and ask first, like the bash 3.2 prompt; never touch worktrees
- [ ] Add tests and docs; replace the guide's by-hand steps

**Notes**:
**Design**: edits users' shell config, so it deserves its own PR and review. Worktrees are plain git worktrees and stay.

### TASK-039 | Pick the branch or worktree with fzf in gitwt new, remove and move
**Status**: backlog  
**Priority**: Medium  
**Category**: CLI  
**Created**: 2026-11-11  
**Tags**: #feature  

TASK-035 adds a picker to `gitwt sw` with no branch. The other commands that take a branch or worktree still need it typed out. Running them with nothing could open the same picker.

**Subtasks**:
- [ ] `gitwt new` with no branch: pick from local branches without a worktree and `<remote>/<branch>` names, so hundreds of remote branches are easy to filter; then behave exactly as `gitwt new <picked>`
- [ ] `gitwt remove` with no target: pick a worktree (the main repo left out); flags typed with it (`--branch`, `--force`) still apply
- [ ] `gitwt move` with no target: pick the worktree; the destination stays an argument
- [ ] Share one picker with TASK-035: fzf when installed, numbered menu otherwise, same `gitwt.picker` setting to turn fzf off
- [ ] Without a terminal, keep today's usage error instead of waiting for input
- [ ] Amend the behaviour spec: Principle 2 (no asking) and the missing-argument cases (ALL-8, SW-5)
- [ ] Add tests, help text and docs

**Notes**:
**Design**: the picker only opens when the argument is missing and there's a terminal, so every typed command behaves as the spec says. Picking a name is the same as typing it: `gitwt new` then `origin/feat/x` runs `gitwt new origin/feat/x`, with the same rules and errors. fzf stays optional.

**Why**: zsh completion has to keep remote branches behind `<remote>/` prefixes to stay usable with hundreds of them (PR #13); fzf filters a flat list by any part of the name.

**Related**: TASK-035 (`sw` picker, built first), PR #14 (behaviour spec).

### TASK-040 | Let AI agents use gitwt and help set it up, with an agent skill
**Status**: done  
**Priority**: Medium  
**Category**: Install  
**Created**: 2026-12-12  
**Finished**: 2026-12-13  
**Tags**: #feature  

AI coding agents don't know gitwt, so they fall back to raw `git worktree` and can't help a user install or configure it. Done means: an agent skill that uses gitwt and helps set it up to the user's preference; a Claude Code plugin to install it; `install.sh --skill`; the guide, README and landing page say how to get it. Branch `feat/agent-skill`; ships after v0.3.0.

**Notes**:
Built on `feat/agent-skill` (rebased onto v0.3.0): the skill, plugin files, `install.sh --skill` with 11 installer tests, a guide section, a README section and a landing-page card. Full suite 406 in bash and zsh on macOS, 2 skips. PR into `dev` being opened. The plugin install works only once this reaches `main`: the marketplace reads the default branch.
PR #17 open into `dev` (https://github.com/ashikahmad/gitwt/pull/17), rebased onto 73740cd; 406 tests pass in bash and zsh.
Result: merged into dev as #17 (merge 5954604) on 2026-12-13, after an independent review whose five findings were fixed in 92880bf. Ships in the next release; the plugin install works once it reaches main.

