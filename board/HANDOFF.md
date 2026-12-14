# gitwt handoff

Written 2026-11-06, updated 2026-12-14 while releasing v0.4.0, so the next session can carry on without the conversation. The board ([`kanban.md`](kanban.md), [read-only view](https://ashikahmad.github.io/Kanban.md/app/?board=https://github.com/ashikahmad/gitwt/blob/dev/board/kanban.md)) has the detail for every task; this file is the map.

## Where things stand

| | |
|---|---|
| Releasing | **v0.4.0**: a PR from `dev` into `main`. Version 0.4.0 is set in `gitwt.sh`, `install.sh`, `.claude-plugin/plugin.json` and the guide's by-hand URLs. The tag `v0.4.0` and its GitHub release must be published on `main` right after the merge: the one-liner and the guide's download links read the tag, and the plugin install reads `main` |
| Released | **v0.3.0** on `main` (`32e9e96`, PR #16), tag `v0.3.0`, [GitHub release](https://github.com/ashikahmad/gitwt/releases/tag/v0.3.0). Before it, v0.2.0 (`0e13fd4`, PR #6) |
| Site | https://ashikahmad.github.io/gitwt/ deployed from `main` by `.github/workflows/pages.yml`; the v0.3.0 deploy succeeded. On `dev` the site builds and `check_links.rb` finds no broken links |
| In v0.4.0 | [#17](https://github.com/ashikahmad/gitwt/pull/17) agent skill, Claude Code plugin and `install.sh --skill`; [#18](https://github.com/ashikahmad/gitwt/pull/18) the guide's worktree hooks are safe with parallel subagents, and the version bump; [#19](https://github.com/ashikahmad/gitwt/pull/19) `switch` takes a worktree's path, `list` shows full paths with `~`; [#20](https://github.com/ashikahmad/gitwt/pull/20) tests give git an identity in every repo they make (they failed on Linux without one) |
| Next | Candidates: TASK-015's CI, TASK-039, TASK-035 |
| Open PRs | the v0.4.0 release PR, `dev` → `main` |
| Tests | 430, all pass in bash 5.3 and zsh 5.9 on macOS, where 2 skip (`sh` is bash; no `/dev/shm`), and in bash 5.2 on Ubuntu as a non-root user with none skipped (`./run_tests.sh`, then `GITWT_TEST_SHELL=zsh ./run_tests.sh`; ~4 min each) |
| After the release | Run the one-liner into a scratch `HOME` (fresh and over 0.3.0) and check the installed files match the tag; check the plugin installs from `main`. 16 merged branches remain on GitHub and can be deleted if the owner agrees |
| Issues | [#11](https://github.com/ashikahmad/gitwt/issues/11) bash tab-completion, a `vote` issue (TASK-037) |

## Notes for the next release

- Releases are several files since v0.3.0: the installer downloads `lib/*.sh` and `lib/help.txt` as well as `gitwt.sh` and `_gitwt`. After v0.3.0 was published, the real one-liner into a scratch `HOME` installed all six files identical to the tag, both fresh and as an upgrade over 0.2.0 (no duplicate `.zshrc` lines); gitwt ran in zsh and bash 5. Repeat that check after each release.

- Release by PR `dev` → `main`, then tag `vX.Y.Z` on `main` at once (the one-liner downloads from the tag). Bump `GITWT_VERSION` in both `gitwt.sh` and `install.sh` first (a test keeps them equal), and the by-hand URLs in `docs/usage.md` (a test checks them). Bump `.claude-plugin/plugin.json`'s version with them too (a test checks they match).
- **Cloud sessions can't push tags or create releases** (tag pushes are cut off; the GitHub tools only read releases). The owner publishes the release on GitHub with a new tag on `main`, which creates the tag; a draft doesn't create it.

## What's been done (merged into `dev`)

| PR | What | Tasks |
|---|---|---|
| #1 | `--from` with no value no longer hangs | 005 |
| #2 | New worktree setup: `.worktreeinclude` copies ignored files; setup script (`.gitwt/post-create` or `gitwt.postCreate`) runs once approved | 004 |
| #3 | `gitwt.path` template for where worktrees go; clearer path clashes | 023, 018 |
| #4 | Usage guide `docs/usage.md`; README trimmed | 024, 017 |
| #5 | `remove` refuses to lose uncommitted work or edited/worktree-only listed files; `--force`; cd handling | 001, 002, 012 |
| #7 | `gitwt move` / `mv` | 003 |
| #8 | Website: hand-written landing page + Just the Docs guide, Catppuccin Latte/Frappé, green accent; deploys from `main` | 034 |
| #9 | `gitwt ls` instant by default (3 git commands), `-l` adds CHANGES, `-s` bare list | 033, 019 |
| #6 | Release v0.2.0 (`dev` → `main`) | |
| #10 | One-line install from the version tag; installer rewritten (two independent reviews, tested on macOS 26 with `/bin/bash` 3.2); bash 3.2 not-supported check in `gitwt`; "What's supported" and Uninstall in the guide | 036, 008, 014, 022 |
| #15 | Every command follows the behaviour spec (v0.3.0): remote branches, strict arguments, `--from` refs, split into `lib/`; playground on the site; installer tests run on macOS | 006, 007, 009, 010, 011, 013, 020, 021 |
| #16 | Release v0.3.0 (`dev` → `main`) | |
| #17 | Agent skill and Claude Code plugin; `install.sh --skill`; worktree hooks in the guide that only touch worktrees they made | 040 |
| #18 | Worktree hooks tell their worktrees from yours by path and branch, safe with parallel subagents; version 0.4.0 | |
| #19 | `switch` takes a worktree's path; `list` shows full paths with `~`, `list -s` plain full paths | |
| #20 | Tests set `GIT_AUTHOR_*`/`GIT_COMMITTER_*` so they pass where git can't guess an email | |

Also on the board: 8 archived `#history` tasks (TASK-025–032) recording what existed before the board.

## Decisions already made

Don't reopen these without a reason:

- **Workflow:** feature branch → PR into `dev` → independent review by a separate agent given the code and spec, not conclusions → fix findings with tests that fail on the reviewed code → merge. Release by PR `dev` → `main`. Board-only and small docs changes go straight to `dev`. Site-only changes may go to `main` between releases so the site updates (the owner OK'd this for #12): merge into `dev`, merge `dev` into `main` (it has release merges `dev` lacks), push, then fast-forward `dev` to `main` so they stay identical. The installer downloads from the version tag, so `main` moving doesn't change what anyone installs. The owner asks for PRs and merges explicitly.
- **Shells:** zsh and bash 4+ (tested: zsh 5.9, bash 5.2 and 5.3). bash 3.2 isn't officially supported (it lacks associative arrays, which `ls` uses). git 2.18+.
- **`remove`:** no prompts, never writes to the main repo; refuses and prints `diff`/`cp` commands. Only files listed in the main repo's `.worktreeinclude` are checked; other ignored files are named in one line.
- **`move`:** no `--force` (unlock locked worktrees explicitly); one generic note after every move about tools that saved the old full path, rather than detecting tools.
- **Setup script:** `gitwt.postCreate` (git config) overrides `.gitwt/post-create`; empty disables; approval by content hash in `gitwt.postCreateApproved`.
- **`ls`:** default reads only git's records; anything that reads every file goes behind `-l`; `-s` stays for scripts and the planned picker.
- **Site:** builds from `main` so it documents the released version; the guide is copied from `docs/usage.md` at build time (one source); the landing page is hand-written, so update it with the README when features change. Light-mode accent is `#307820` (Catppuccin Latte green darkened for 4.5:1 contrast); dark uses Frappé's `#a6d189`.
- **Install:** the one-liner downloads from the version tag, not `main`. Homebrew left for later.
- **bash 3.2:** not supported. `gitwt` checks once at the top and stops every command (help and version too) with two lines: the fact and the site link. Neither script tells people to change shells; the guide lists options (use zsh or a newer bash alongside, without changing the default). The installer checks the login shell (`$SHELL`), not the bash running it (on a Mac that's always 3.2), asks on `/dev/tty` before changing anything (default no), and on yes also sets up zsh if installed.
- **Demand:** "not yet" features get a GitHub issue with the `vote` label; people 👍 it, and the guide/site link to it where the gap shows. Bash completion is #11.

## Backlog worth picking up next

- **TASK-038:** an uninstaller (`install.sh --uninstall`); the guide has by-hand steps meanwhile. Edits shell config, so its own PR and review.
- **TASK-037:** bash tab-completion, only if #11 gets votes.

- **TASK-035:** `gitwt sw` with no branch opens a picker (fzf if installed, numbered menu otherwise), using `ls -s`'s single-call list.
- **TASK-015:** CI is what's left: the suite already runs under zsh and on macOS. **TASK-016:** tests from a fresh clone.

## Working notes and gotchas

- **Tests:** `git submodule update --init` first, then `./run_tests.sh` (bats, ~4 min). `GITWT_TEST_SHELL=zsh ./run_tests.sh` runs every gitwt command in the tests under zsh instead (the installer tests don't use it); it catches zsh-only bugs such as a local named `path`, or `$x:r` read as a history modifier. `test/completion.bats` checks `_gitwt` in zsh. Check zsh by hand too: `zsh -f -c 'source ./gitwt.sh; …'`, and interactively via `script -qec "zsh -f -i" /dev/null`. `test/install.bats` uses a fake `curl`, a fake `uname` (Linux unless a test calls `_on_macos`) and a stub login shell reporting bash 5 (`/bin/bash` is 3.2 on macOS), and runs from an unrelated folder; with no `setsid` (macOS) it uses perl's, and it drives BSD `script` too; the read-only-file test skips as root, so check that case as a non-root user (`runuser -u nobody …`).
- **zsh traps found this session:** re-declaring `local x` inside a loop prints `x=…`; a process substitution `< <(…)` doesn't get Ctrl-C in interactive zsh (use `$(…)`); pattern-matching against one long string is slow (use associative arrays); unquoted variables don't word-split.
- **Speed:** every `$(func)` is a subshell; in loops, have helpers set variables instead.
- **Counting characters:** mawk counts bytes; measure widths in bash with a UTF-8 locale.
- **Site preview:** in a copy of `site/`, run `./prepare.sh <repo> .`, then `bundle install` (set `BUNDLE_PATH` to a scratch folder) and `bundle exec jekyll build -d <out>`, then `ruby check_links.rb <out> /gitwt`; serve `<out>`'s parent and open `/gitwt/`. The Pages host is blocked in the sandbox; screenshots via Playwright's Chromium.
- **Docs pages:** `site/split_guide.rb` splits `docs/usage.md` at build time, one page per `##` section and one child page per command, rewrites `#anchor` links to the page that holds them, and makes `/docs/` forward old one-page anchors (such as `/docs/#whats-supported`, printed by gitwt 0.2.0). A new `##` section in the guide becomes a page by itself. The deploy fails if `check_links.rb` finds a broken link.
- **Board:** Kanban.md format v3 (`ashikahmad/Kanban.md`, public; clone it to check parsing with its `core/board.js`). Finished tasks get `**Finished**: <date>`; history lives in `archive.md`. The read-only viewer shows `dev`; raw GitHub files can lag a few minutes after a push.
- **Commits:** end with the `Co-Authored-By` and `Claude-Session` trailers; PR bodies follow the earlier PRs' layout (Summary, Evidence, Merge Danger) and end with the Claude Code line.
