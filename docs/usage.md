# gitwt usage guide

Everything gitwt does, how to use it, and what happens when something goes wrong. For a short overview, see the [README](../README.md).

- [Install](#install): [what's supported](#whats-supported), [ways to install](#ways-to-install), [uninstall](#uninstall)
- [How gitwt works](#how-gitwt-works): [the rules](#the-rules), [naming a branch](#naming-a-branch), [naming a worktree](#naming-a-worktree), [paths](#what-paths-are-relative-to), [common tasks](#common-tasks)
- [Commands](#commands): [`new`](#gitwt-new), [`switch`](#gitwt-switch), [`remove`](#gitwt-remove), [`move`](#gitwt-move), [`list`](#gitwt-list), [`version` and `help`](#gitwt-version-and-gitwt-help)
- [Where worktrees go](#where-worktrees-go)
- [Setting up new worktrees](#setting-up-new-worktrees)
- [Settings](#settings)
- [Using gitwt in scripts](#using-gitwt-in-scripts)
- [Using gitwt with AI agents](#using-gitwt-with-ai-agents): [install the skill](#install-the-skill), [Claude Code's own worktrees](#claude-codes-own-worktrees)
- [Zsh tab-completion](#zsh-tab-completion)
- [Troubleshooting](#troubleshooting)
- [Known limitations](#known-limitations)

---

## Install

gitwt is a shell function, so it has to be sourced into your shell rather than run as a program. That's what lets it `cd` you into a worktree.

### What's supported

| | Supported | Tested with | Not supported |
|---|---|---|---|
| **Systems** | macOS, Linux | Linux; macOS 26 | Windows, except through WSL (untested) |
| **Shells** | zsh; bash 4 or newer | zsh 5.9, bash 5.2 and 5.3 | bash 3.2, macOS's `/bin/bash`; fish and other shells |
| **git** | 2.18 or newer | 2.43 | older |
| **Tab-completion** | zsh | zsh 5.9 | bash (not yet: [👍 the issue](https://github.com/ashikahmad/gitwt/issues/11) if you'd use it) |
| **Installer** | any bash, including macOS's 3.2, with `curl` or `wget` | bash 5.2; macOS's bash 3.2 | sh, without bash |

**Which shell am I using?** `echo $SHELL` shows your default shell; in bash, `echo $BASH_VERSION` shows its version. On macOS, zsh has been the default since macOS 10.15 (Catalina), so most Macs are ready. macOS's own bash, `/bin/bash`, is 3.2: there every `gitwt` command stops with a message saying it isn't supported, and the installer asks before installing.

**If your shell is bash 3.2,** you don't have to change it. Any of these works:

- **Use gitwt from zsh, without changing your default shell.** zsh comes with macOS, and most Linux systems have a `zsh` package. Type `zsh` in a terminal when you want gitwt; `exit` takes you back. If zsh is installed, the installer sets up `~/.zshrc` for this too.
- **Install a newer bash** alongside the old one: on macOS with [Homebrew's bash](https://formulae.brew.sh/formula/bash) (`brew install bash`), elsewhere with your system's package manager. Start it by name (`bash` once it's first in your `PATH`) when you want gitwt.
- **Make either one your default shell,** if you'd like: `chsh -s <path to the shell>`, which must be listed in `/etc/shells`. Apple explains it for zsh in [Use zsh as the default shell on your Mac](https://support.apple.com/en-us/102360).

### Ways to install

**With one command:**

```bash
curl -fsSL https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh | bash
```

Then open a new terminal, or run `source ~/.zshrc` (or `~/.bashrc`).

The installer:

- puts `gitwt.sh`, `_gitwt` and the `lib/` folder in `~/.config/gitwt/`, downloaded from this version's release tag, so a version always installs the same files,
- adds the lines that load them to the config of your login shell (`~/.zshrc` or `~/.bashrc`, created if missing), and of the other shell if its config exists. zsh also gets tab-completion; a `.zshrc` it creates turns on `compinit` for that. It respects `ZDOTDIR`, even when set in `~/.zshenv`,
- for bash on macOS, whose terminals start login shells, also adds the line to `~/.bash_profile` (or `.bash_login` or `.profile`, whichever bash reads), unless that file already reads `~/.bashrc`. If your shell is a bash older than 4, it says gitwt doesn't support it and asks before changing anything (in a script, with no terminal to ask, it installs nothing unless `GITWT_INSTALL_ANYWAY=1` is set),
- skips a line that's already there, written any common way (`~/`, `$HOME/`, the full path or `$XDG_CONFIG_HOME/`; `source` or `.`), but not one that's commented out or inside quotes. If an older install put the lines in `.zprofile`, it adds them to `.zshrc` too and says you can delete the old ones,
- leaves alone installed files that are links to another copy, or part of a git clone at `~/.config/gitwt` (update those with `git pull`),
- needs bash, and `curl` or `wget`, and checks that what it downloaded is really gitwt before installing anything.

**To read it first:**

```bash
cd "$(mktemp -d)"
curl -fsSLO https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh
less install.sh
bash install.sh
```

It's run from an empty temporary folder because, next to gitwt's own files, the installer installs those instead of downloading.

**From a clone:** `git clone https://github.com/ashikahmad/gitwt.git && bash gitwt/install.sh`. This copies the clone's files instead of downloading, so it installs whatever the clone has checked out.

**With the agent skill:** add `--skill` (`… | bash -s -- --skill`) to also install gitwt's [skill for AI agents](#install-the-skill) for Claude Code. Without it, a first install asks, when Claude Code is set up and there's a terminal.

**Another version:** `GITWT_REF` picks the branch or tag to download, for example `… | GITWT_REF=main bash` for the latest unreleased changes.

**By hand:**

```bash
mkdir -p ~/.config/gitwt/lib
for f in lib/args.sh lib/text.sh lib/paths.sh lib/help.txt _gitwt gitwt.sh; do
  curl -fsSL -o ~/.config/gitwt/$f https://raw.githubusercontent.com/ashikahmad/gitwt/v0.4.0/$f
done
```

(`v0.4.0` is this version's tag; the one-line install uses the same files. `gitwt.sh` loads the files in `lib/` from next to itself, following a symlink to it.) Then add to `~/.zshrc` or `~/.bashrc`:

```bash
source "$HOME/.config/gitwt/gitwt.sh"
source "$HOME/.config/gitwt/_gitwt"   # zsh only, after compinit
```

**To update**, run the install command again. It replaces the files and adds nothing twice. Files it left alone (links to another copy, or a git clone at `~/.config/gitwt`) are updated where they live, for example with `git -C ~/.config/gitwt pull`.

**A shorter name:** `alias gwt=gitwt` in your shell config.

### Uninstall

There's no uninstaller yet. By hand:

1. Delete the folder: `rm -r ~/.config/gitwt`
2. In `~/.zshrc`, `~/.bashrc`, and on macOS `~/.bash_profile` (or `.bash_login` or `.profile`), delete the lines the installer added. Each comes after a `# gitwt — git worktree helper` comment:

   ```bash
   # gitwt — git worktree helper
   source "$HOME/.config/gitwt/gitwt.sh"
   ```

3. If you installed the [agent skill](#install-the-skill) with the installer: `rm -r ~/.claude/skills/gitwt` (or `$CLAUDE_CONFIG_DIR/skills/gitwt` if you set `CLAUDE_CONFIG_DIR`). As a Claude Code plugin: `/plugin uninstall gitwt@gitwt`.
4. Open a new terminal. Worktrees you made stay where they are; they're plain git worktrees, so `git worktree list` and `git worktree remove` still manage them.

---

## How gitwt works

A few rules explain every command, and the tasks at the end show them in use. The command pages add the details; the [behaviour spec](https://github.com/ashikahmad/gitwt/blob/main/docs/behaviour.md) lists every case.

### The rules

1. **It does what you named, or it fails and tells you what to type.** gitwt never guesses between two meanings. When something is ambiguous or unsafe, it stops and prints the exact command for each choice.
2. **No network unless you say `--fetch`.** Without it, gitwt uses what your last `git fetch` saw, and says `as of your last fetch` whenever it uses a remote's branch.
3. **`--fetch` happens first.** gitwt fetches the remotes involved, then makes every decision with what it fetched, by the same rules as without it.
4. **Nothing is lost without `--force`.** Uncommitted changes, edited `.worktreeinclude` files and unmerged commits stop `remove`; a move or fast-forward that isn't safe is refused.
5. **A refused command changes nothing,** apart from what `--fetch` fetched. Checks run before anything is created, moved or deleted.

### Naming a branch

`gitwt new <branch>` looks for it in this order, and uses the first that applies:

1. **Your local branch** of that name.
2. **The one remote branch** of that name, as a new local branch tracking it. If several remotes have it, gitwt names `gitwt new <remote>/<branch>` for each (or `checkout.defaultRemote` picks one).
3. **A new branch**, from the branch you're on, or from `--from <base>`.

To pick a remote's branch yourself, name it: `gitwt new origin/feature/x` gives you local `feature/x` tracking `origin/feature/x`. If you already have `feature/x`, it's fast-forwarded when it's behind, used as it is when it's ahead (gitwt says so), and refused when the two have diverged. A local branch literally named `origin/x` comes first, as in git, and gitwt says so.

`--from <base>` is only for new branches, and is looked up as a local branch, then `<remote>/<branch>`, then a tag, then a commit.

### Naming a worktree

`switch`, `remove` and `move` act on a worktree that already exists:

| You type | It means |
|---|---|
| A branch name | The worktree that has that branch checked out |
| `.`, `..`, or anything starting with `/`, `./`, `../` or `~` | A path: the worktree whose top folder that is. This is how you name a detached worktree |

All three take either. A path inside a worktree, such as `./src`, is refused rather than taken to mean the whole worktree. Any PATH that `gitwt list` shows can be pasted as a path, from anywhere.

### What paths are relative to

| Path | Relative to |
|---|---|
| `gitwt.path` | The main repo's root, wherever you run gitwt from |
| `.worktreeinclude` | The main repo's root: it's read from there, and its files are copied from there |
| `gitwt.postCreate` | The repo's root: a path inside the repo, run in the new worktree |
| A path you name: `switch <path>`, `remove <path>`, `move <path> <new-path>` | Your current folder, as in any shell command |
| The PATH column of `gitwt list` | Nothing: it's the full path, with your home folder written `~`, so it works from anywhere |

Every command works the same from the main repo or from any of its worktrees.

### What `gitwt new` does, in order

1. With `--fetch`, fetch the remotes involved.
2. Decide which branch you mean, and stop if it's unsafe or ambiguous.
3. If the branch already has a worktree, `cd` there, and stop.
4. Work out the folder from `gitwt.path`, and stop if the template is invalid or the folder is taken.
5. Create or fast-forward the branch, and add the worktree.
6. If the worktree is inside the main repo and not ignored, print how to hide it.
7. Copy the files listed in the main repo's `.worktreeinclude`, and run the setup script if it's approved.
8. `cd` into the worktree.

Some combinations worth knowing:

- **Custom paths and setup work together.** Files are copied and the script runs wherever the worktree goes, including `{branch}` paths and paths through a symlink.
- **Worktrees inside the repo don't copy each other's files.** With `.worktrees/{slug}` and `**/.env` listed, a sibling worktree's `.env` isn't copied into the new one; only the main repo's files are.
- **Symlinked paths:** when `gitwt.path` goes through a symlink, `GITWT_WORKTREE` holds the path through the symlink, not the resolved one. Both work.
- **One list, both ways.** The main repo's `.worktreeinclude` decides what's copied into a new worktree and what's checked before one is removed. An unchanged copy is removed quietly; one you edited, or a listed file you created in the worktree, stops `gitwt remove`.

### Common tasks

```bash
gitwt new feature/x --from main --fetch     # start work off the latest main
gitwt new feature/x                         # a teammate's branch you don't have yet: track it
gitwt new origin/feature/x --fetch          # a PR's branch, brought up to date
gitwt new feature/x --fetch                 # your branch, fast-forwarded to its upstream (refused if checked out)
gitwt sw main                               # back to the main repo
gitwt rm feature/x --branch                 # done: remove the worktree and the merged branch
gitwt rm feature/x --branch --force         # squash-merged: git can't see it's merged
git branch -m feature/x feature/y && gitwt mv feature/y   # rename the branch, then its folder
gitwt ls                                    # a detached worktree has no branch to name it by,
gitwt rm ~/code/worktrees/myrepo/old-experiment   # so paste its PATH
```

---

## Commands

Every command takes `-h` or `--help` for its usage, and `--` to end its flags. A typo in a flag, an extra argument or an unknown command fails before anything runs, and names the closest command when there's a clear one. The exact behaviour of every command, case by case, is in the [behaviour spec](https://github.com/ashikahmad/gitwt/blob/main/docs/behaviour.md).

All commands work from the main repo or from any of its worktrees.

### `gitwt new`

```text
gitwt new <branch> [--from <base>] [--fetch]
```

Makes sure `<branch>` has a worktree, then `cd`s you into it. What it does depends only on what you typed and what's in the repo:

| You type | It uses |
|---|---|
| `<branch>`, a local branch | That branch. If it already has a worktree, gitwt switches you there |
| `<branch>`, not local, on one known remote | A new local branch tracking that remote's branch. With several remotes, `checkout.defaultRemote` picks one, or gitwt names `gitwt new <remote>/<branch>` for each |
| `<branch>`, nowhere | A new branch from the current branch (or `--from <base>`), with no upstream |
| `<remote>/<branch>` | Your local `<branch>`, tracking that remote's branch. An existing local branch that's behind is fast-forwarded, unless it's checked out somewhere; one that's diverged or tracks something else is refused |

```bash
gitwt new feature/dark-mode                       # branch off the current branch
gitwt new feature/dark-mode --from develop        # branch off develop
gitwt new feature/dark-mode --from main --fetch   # fetch first, branch off the latest main
gitwt new fix/login-bug                           # existing branch: just add a worktree
gitwt new origin/feature/review-me                # someone else's branch, as your local branch
```

**`--from <base>`** says where a new branch starts: a local branch, `<remote>/<branch>`, a tag or a commit, looked up in that order. It's only for new branches: with a branch that already exists, locally or on a remote, it fails. `--from=<base>` also works.

**`--fetch`** means "use the latest". gitwt fetches the remotes involved first (never any others), then decides by the same rules with what it fetched:

| Situation | With `--fetch` |
|---|---|
| An existing branch is behind its upstream | It's fast-forwarded, unless it's checked out somewhere: then gitwt fails and prints the `git merge --ff-only` to run there |
| A new branch's base is behind its upstream | The new branch starts from the upstream |
| Either has diverged from its upstream | Fails, naming the commands for each choice. gitwt never asks |
| Its upstream was deleted on the remote | Uses yours, and says so |
| `--from <tag>` | Fetches that tag by name. If the remote moved it, fails, naming `git fetch <remote> --force tag <tag>` |

Without `--fetch`, gitwt never touches the network, and says `as of your last fetch` whenever it uses a remote's branch.

After the worktree is created, gitwt [sets it up](#setting-up-new-worktrees) (copies listed files, runs your setup script) and moves you into it.

### `gitwt switch`

```text
gitwt switch <branch or path>      # alias: gitwt sw
```

`cd`s into the worktree that has `<branch>` checked out, or the one whose top folder is `<path>` (a path is `.`, `..`, or starts with `/`, `./`, `../` or `~`). It looks the worktree up from git, so it finds any worktree, wherever it is and however it was created.

A path is how to reach a detached worktree: paste its PATH from `gitwt list`, such as `gitwt sw ~/code/worktrees/myapp/review`. The label `list` shows for it, such as `(detached:abc1234)`, isn't a name, since it changes with every commit there; `gitwt switch` with that label prints the command with its path. When a branch has no worktree, or names a remote's branch, the error says which command to run instead, such as `gitwt new <branch>`.

### `gitwt remove`

```text
gitwt remove <branch or path> [--branch] [--force]      # alias: gitwt rm
```

Removes the worktree that has `<branch>` checked out, or the one whose top folder is `<path>` (a path is `.`, `..`, or starts with `/`, `./`, `../` or `~`; that's how to name a detached worktree). A path inside a worktree is refused, so `gitwt remove ./src` can't remove the whole worktree by accident. If your shell is inside it, gitwt moves you to the main repo, but only once removal is going ahead: if it's refused, you stay where you are.

Before removing, gitwt checks that nothing would be lost:

| In the worktree | What happens |
|---|---|
| Uncommitted changes or untracked files | Refuses. Commit or stash them first |
| Initialised submodules | Refuses, since they'd be deleted with it |
| A file listed in [`.worktreeinclude`](#copy-ignored-files-worktreeinclude), unchanged from the main repo's copy | Removes it quietly: the main repo still has it |
| A listed file changed in the worktree | Refuses, and prints a `diff` command to compare it with the main repo's copy |
| A listed file that exists only in the worktree | Refuses, and prints a `cp` command to copy it to the main repo. It also warns if the main repo doesn't ignore that file, since a copy there could be committed |
| Other ignored files, such as `node_modules/` or `dist/` | Removes them, and names them in one line. Without a `.worktreeinclude`, it suggests adding one |

gitwt never asks a question here and never writes to the main repo; it refuses and says what to do. So it behaves the same in a terminal and in scripts.

```text
$ gitwt remove feature/x
Error: removing this worktree would lose files listed in .worktreeinclude.
Changed here, so they differ from the main repo's copy. To compare:
  diff '/code/myrepo/.env' '/code/worktrees/myrepo/feature-x/.env'
To remove it anyway and lose them: gitwt remove feature/x --force
```

- **`--force`** skips these checks and removes the worktree anyway, permanently discarding uncommitted work and ignored files. Check what you'd lose first. It doesn't unlock a locked worktree: run `git worktree unlock <path>` first.
- **`--branch`** also deletes the local branch, but only when none of its commits would be lost: they're all in its upstream or, with no upstream or a deleted one, in the main repo's current branch. Where you run the command doesn't matter, and it's checked before anything is removed. A squash- or rebase-merged branch fails this check. With `--force`, the branch is deleted anyway, and gitwt prints the `git branch <name> <sha>` command that brings it back. On a branch with no worktree, `--branch` just deletes the branch, by the same rules.
- **A worktree whose folder is gone** (`(stale)` in `gitwt list`): gitwt removes git's record of that one worktree, and leaves other stale records alone.
- **The main repo can't be removed**, by branch or by path.
- **Only the main repo's copy is compared.** gitwt doesn't check other worktrees, and `.worktreeinclude` is read from the main repo, the same list used when [copying files in](#copy-ignored-files-worktreeinclude).

### `gitwt move`

```text
gitwt move <branch or path> [<new-path>]      # alias: gitwt mv
```

Moves the worktree that has `<branch>` checked out, or the one whose top folder is `<path>`, to another folder. A detached worktree is named by its path, and needs a `<new-path>`, since there's no branch for `gitwt.path` to place. `<new-path>` never renames the branch.

```bash
git branch -m feature/old feature/new
gitwt move feature/new                       # folder follows: feature-old → feature-new
gitwt move feature/new ~/archive/            # into ~/archive/, as feature-new
gitwt move feature/new ../somewhere-else     # to exactly ../somewhere-else
```

- **Without `<new-path>`,** it goes where [`gitwt.path`](#where-worktrees-go) puts that branch. Use this after renaming a branch with `git branch -m`, or after changing `gitwt.path`.
- **With `<new-path>`,** a relative path starts from your current folder. If it's an existing folder, or ends in `/`, the worktree goes inside it, keeping its folder name, like `mv`. A symlink to a folder isn't followed: it counts as the destination itself, which already exists, so the move is refused. Naming the worktree's current folder just says it's already there.
- **Missing parent folders are created,** and removed again if the move fails.
- **If you're inside the worktree,** you're moved with it, to the same subfolder.

**Everything moves as it is.** git renames the folder in one step, so staged, modified, untracked and ignored files, `.env` included, all arrive unchanged, and `git status` reads the same afterwards. There's nothing to check first, and a failed move changes nothing.

**What can break** is anything that saved the worktree's old full path. gitwt says so after every move:

```text
Done. Files are unchanged. Anything that saved the old full path may need recreating or
restarting: virtualenvs, build caches, absolute symlinks, or programs still running there.
```

| Thing | What to do |
|---|---|
| Python virtualenv inside the worktree | Recreate it, e.g. `rm -rf .venv && python -m venv .venv`, then reinstall |
| Build folders that store full paths (CMake, some caches) | Clean and rebuild |
| Symlinks pointing at the old full path | Recreate them; relative symlinks are fine |
| Editors, dev servers or shells open in the old folder | Reopen or restart them there |
| The setup script | Isn't rerun; run it by hand if it's needed |

**Refused, with nothing changed:**

| Case | Why |
|---|---|
| The main repo's branch | The main repo can't be moved with gitwt |
| Destination already exists | Without `<new-path>`, it also says which branch or repo has the folder |
| Destination inside the worktree itself, including through a symlink | Can't move a folder into itself |
| A file where a folder should be on the destination path | It can't hold the destination |
| A locked worktree | Unlock it with `git worktree unlock <path>` if the lock is no longer needed |
| Another drive | git can only move within one drive. Push or commit, remove the worktree, then create it again there with the `git worktree add` command gitwt prints. `gitwt new` can't, since it always uses `gitwt.path` |
| A worktree with submodules | git doesn't support it. Push or commit, remove it, then create it again there with the `git worktree add` command gitwt prints |

### `gitwt list`

```text
gitwt list [-l|--long | -s|--short]    # alias: gitwt ls
```

Shows every worktree of the repo, with `*` on the one you're in. It's instant, however many worktrees there are:

```text
$ gitwt ls
  BRANCH               SYNC       LAST COMMIT      PATH
  ------------------   --------   --------------   ----------------------------------------
  main                 1 behind   49 minutes ago   ~/code/myapp
  feature/dark-mode    1 ahead    49 minutes ago   ~/code/worktrees/myapp/feature-dark-mode
* feature/search       -          49 minutes ago   ~/code/worktrees/myapp/feature-search
  fix/login-timeout    2 ahead    49 minutes ago   ~/code/worktrees/myapp/fix-login-timeout   (locked)
  (detached:ec13cda)   -          49 minutes ago   ~/code/worktrees/myapp/review
```

`-l` / `--long` adds what's changed in each worktree:

```text
$ gitwt ls -l
  BRANCH               SYNC       CHANGES                               LAST COMMIT      PATH
  ------------------   --------   -----------------------------------   --------------   ----------------------------------------
  main                 1 behind   ✓ clean                               49 minutes ago   ~/code/myapp
  feature/dark-mode    1 ahead    1 modified · 1 untracked              49 minutes ago   ~/code/worktrees/myapp/feature-dark-mode
* feature/search       -          1 staged · 1 modified · 3 untracked   49 minutes ago   ~/code/worktrees/myapp/feature-search
  fix/login-timeout    2 ahead    1 staged                              49 minutes ago   ~/code/worktrees/myapp/fix-login-timeout   (locked)
  (detached:ec13cda)   -          ✓ clean                               49 minutes ago   ~/code/worktrees/myapp/review
```

| Column | Shows |
|---|---|
| BRANCH | The branch, `(detached:<sha>)`, `(stale)` for a worktree that's gone from disk, or `(bare)` for a bare repo |
| SYNC | Commits ahead and behind the branch's upstream, as of your last fetch. `✓ clean` means in step; `-` means no upstream, or detached |
| CHANGES | `-l` only. Conflicted, staged, modified and untracked file counts, or `✓ clean`; `?` if git couldn't read the worktree |
| LAST COMMIT | How long ago the worktree's current commit was made |
| PATH | The full path, with your home folder written `~`, so you can paste it into `cd`, `gitwt switch`, `remove` or `move` from anywhere (for `cd`, quote a path with spaces after the `~`: `~/'my code'/x`). `(locked)` after it marks a worktree locked with `git worktree lock` |

Columns are as wide as their contents, counted in characters in a UTF-8 locale (under `LC_ALL=C`, rows with `✓` can be 2 short). If any worktree is stale, `list` ends with the `gitwt remove` command for each one, which drops just that record.

**Why CHANGES needs `-l`:** everything else comes from git's own records in three git commands, whatever the number of worktrees. Counting changes means running `git status` in each worktree, which reads every file, so it takes longer with many or large worktrees. `-l` runs up to 8 at a time.

**`-s` / `--short`** lists just the branch and full path, with no header, which makes it easy to use in scripts. It writes paths out in full, never with `~`, which a script's quotes would keep from expanding. It runs a single git command:

```text
$ gitwt ls -s
  main                 /home/you/code/myapp
  feature/dark-mode    /home/you/code/worktrees/myapp/feature-dark-mode
* feature/search       /home/you/code/worktrees/myapp/feature-search
  fix/login-timeout    /home/you/code/worktrees/myapp/fix-login-timeout
  (detached:ec13cda)   /home/you/code/worktrees/myapp/review
```

### `gitwt version` and `gitwt help`

`gitwt version` (also `--version`, `-v`) prints the version. `gitwt help`, or `gitwt` alone, lists the commands, one line each, with links to this guide. `gitwt <command> --help` (or `gitwt help <command>`) prints that command's usage, its arguments and flags in a line each, and a link to its page here. Both come from one file, `lib/help.txt`.

---

## Where worktrees go

By default, a new worktree goes next to your repo:

```text
../worktrees/<repo>/<slug>
```

The slug is the branch name with each `/` turned into `-`:

| Branch | Worktree |
|---|---|
| `feature/dark-mode` | `../worktrees/myrepo/feature-dark-mode` |
| `feature/auth/oauth` | `../worktrees/myrepo/feature-auth-oauth` |
| `hotfix` | `../worktrees/myrepo/hotfix` |

### Choose your own layout: `gitwt.path`

Set the `gitwt.path` git config to a template:

```bash
git config --global gitwt.path '~/worktrees/{repo}/{slug}'   # all your repos
git config gitwt.path '.worktrees/{slug}'                    # this repo only
git config --unset gitwt.path                                # back to the default
```

| Placeholder | For `feature/dark-mode` in `myrepo` |
|---|---|
| `{repo}` | `myrepo`, the main repo's folder name |
| `{slug}` | `feature-dark-mode` |
| `{branch}` | `feature/dark-mode`, which makes nested folders |

| `gitwt.path` | Worktree |
|---|---|
| `../worktrees/{repo}/{slug}` (default) | `../worktrees/myrepo/feature-dark-mode` |
| `../{repo}-worktrees/{slug}` | `../myrepo-worktrees/feature-dark-mode` |
| `../{repo}-{slug}` | `../myrepo-feature-dark-mode` |
| `~/worktrees/{repo}/{branch}` | `~/worktrees/myrepo/feature/dark-mode` |
| `.worktrees/{slug}` | `.worktrees/feature-dark-mode`, inside the repo |

**Rules:**

- The template must contain `{slug}` or `{branch}`, or every worktree would get the same folder.
- Only `{repo}`, `{slug}` and `{branch}` are allowed.
- Use `~` for your home folder. Shell variables such as `$HOME` aren't expanded, so they're rejected.
- Relative paths start from the main repo's root, wherever you run gitwt from.
- It's a normal git setting: a repo's value beats the global one, and `includeIf` can set it per folder. A cloned repo can't set it for you.
- Changing it only affects new worktrees. Existing ones stay where they are, and `switch`, `remove` and `list` still find them.

gitwt checks the template before creating anything, so a bad one never leaves a half-made branch.

### Worktrees inside the repo

With a path like `.worktrees/{slug}`, the main repo sees each worktree as an untracked folder. gitwt notices and tells you how to hide it on your machine:

```bash
echo '.worktrees/' >> .git/info/exclude
```

Or add `.worktrees/` to `.gitignore` to hide it for everyone.

### Path clashes

Different branches can map to the same folder:

- With `{slug}`, `feature/a-b`, `feature-a/b` and `feature-a-b` all become `feature-a-b`.
- A global template without `{repo}` puts every repo's worktrees in one folder.
- Two repos with the same folder name clash even with `{repo}`.

When the folder is taken, `gitwt new` stops without creating anything and says what's there: another branch's worktree, a detached worktree, a checkout of another repo, or something that isn't a worktree. Using `{branch}` instead of `{slug}` keeps the first kind apart.

---

## Setting up new worktrees

A new worktree has your committed files but not your ignored ones (such as `.env`), and nothing installed. `gitwt new` can do both, every time, for new and existing branches.

### Copy ignored files: `.worktreeinclude`

Create `.worktreeinclude` in the main repo's root, using gitignore syntax:

```gitignore
.env
.env.local
config/*.json
```

On `gitwt new`, a file is copied from the main repo into the new worktree when it matches this list **and** git ignores it. So a listed file that's committed, or untracked but not ignored, is left alone.

- Files always come from the main repo, even if you run `gitwt new` inside another worktree.
- Anything already in the new worktree is kept, not overwritten.
- Folders, file permissions and symlinks are kept.
- `.worktreeinclude` doesn't have to be committed: it's read from the main repo's folder.

### Run a setup script

gitwt can run a script inside each new worktree, for example to install dependencies. Which script:

| `gitwt.postCreate` | `.gitwt/post-create` exists | Runs |
|---|---|---|
| Not set | No | Nothing |
| Not set | Yes | `.gitwt/post-create` |
| Set to a path | Either | Only that file |
| Set to `""` | Either | Nothing: setup is off |

**A gitwt-only script:** commit an executable `.gitwt/post-create`:

```bash
mkdir -p .gitwt
printf '#!/bin/sh\nset -e\nnpm install\n' > .gitwt/post-create
chmod +x .gitwt/post-create
git add .gitwt/post-create && git commit -m "Add worktree setup script"
```

**A script you also run by hand,** such as `scripts/setup.sh`:

```bash
git config gitwt.postCreate scripts/setup.sh            # this repo
git config --global gitwt.postCreate scripts/setup.sh   # every repo that has it
```

The path is relative to the repo root and must stay inside the repo. If it's missing, not executable or outside the repo, gitwt warns and runs nothing; it doesn't fall back to `.gitwt/post-create`.

**What the script gets:**

| | |
|---|---|
| Working folder | The new worktree |
| `GITWT_BRANCH` | The branch name |
| `GITWT_WORKTREE` | The new worktree's full path |
| `GITWT_MAIN_ROOT` | The main repo's full path |
| Files | Anything from `.worktreeinclude` is already copied |
| Input | Your terminal, so it can ask questions |

The `GITWT_*` variables are only set when gitwt runs the script, so a script you also run by hand should work without them.

**Requirements:** the script needs a shebang line (`#!/bin/sh`) and the executable bit. git stores that bit; on Windows, use `git update-index --chmod=+x <file>`. The script is read from the new worktree, so the branch you create or attach must contain it.

### Approving the script

The script comes from the repo, and a branch can change it, so gitwt asks before running a version it hasn't seen:

```text
This repo has a setup script that hasn't been approved: …/scripts/setup.sh
Review it first if you're unsure. Run it now and whenever it's unchanged? [y/N]
```

- **`y`** saves the script's fingerprint and runs it. It runs without asking until the script changes.
- **Anything else** skips it this time and saves nothing.
- **No terminal** (scripts, CI): an unapproved script is skipped with a note.

The approval is stored in the repo's local git config, so it's shared by all its worktrees. Only one version is approved at a time: branches with different versions each ask again. It covers only the script file; if the script runs other files from the repo, changes to those aren't checked, so review what it calls too.

```bash
git config --get gitwt.postCreateApproved                                                 # what's approved
git config gitwt.postCreateApproved "$(git hash-object --no-filters .gitwt/post-create)"  # approve without the prompt
git config --unset gitwt.postCreateApproved                                               # ask again next time
```

For `gitwt.postCreate`, use that file's path in the `hash-object` command.

### When setup fails

If a listed file can't be copied, or the script fails, or `gitwt.postCreate` points at an unusable file:

- you get a warning,
- the worktree is kept and you're moved into it,
- the rest of setup still runs (a failed copy doesn't skip the script),
- `gitwt new` returns 1.

There's no command to rerun setup. Fix the cause, then run the script by hand from the worktree, setting the `GITWT_*` variables yourself if it uses them.

---

## Settings

All settings are git config keys. Set them per repo with `git config`, or for all repos with `git config --global`.

| Key | Does | Default | Set |
|---|---|---|---|
| `gitwt.path` | Template for new worktree paths | `../worktrees/{repo}/{slug}` | Repo or global |
| `gitwt.postCreate` | Setup script to run instead of `.gitwt/post-create`; `""` turns setup off | Not set: `.gitwt/post-create` | Repo or global |
| `gitwt.postCreateApproved` | Fingerprint of the approved setup script | Not set | Stored by gitwt in the repo's config |

Files gitwt reads:

| File | Read from | Does |
|---|---|---|
| `.worktreeinclude` | Main repo | Lists ignored files to copy into new worktrees |
| `.gitwt/post-create` | New worktree | Default setup script |

---

## Using gitwt in scripts

- **Without a terminal,** an unapproved setup script is skipped. Approve it in advance with the `hash-object` command [above](#approving-the-script).
- **gitwt never asks a question,** except to approve a setup script in a terminal. Where a choice is needed, it fails and prints the command for each one.
- **`gitwt new` can return 1 after creating the worktree,** when setup fails. Check the exit status, not just whether the folder exists.
- **A failure returns non-zero** and prints to stderr, so `gitwt new x || exit` stops a script before it works in the wrong folder.

---

## Using gitwt with AI agents

gitwt suits AI coding agents: it never asks a question (apart from approving a setup script), a refused command changes nothing and prints the commands to run instead, and it doesn't use the network unless told to. An agent running it still needs to know a few things, such as that gitwt's `cd` ends with each command, so gitwt comes with a short [agent skill](https://github.com/ashikahmad/gitwt/blob/main/skills/gitwt/SKILL.md). With it, an agent:

- uses gitwt in its own commands: loads it first, gets the worktree's full path, checks exit statuses, and leaves `--force` and `--fetch` to you,
- never approves a repo's setup script for you: it shows you the command, and you decide,
- can set gitwt up the way you like: install it, choose where worktrees go, which ignored files to copy and what setup to run. It asks first, and changes things only once you agree.

### Install the skill

**In Claude Code,** as a plugin:

```text
/plugin install gitwt --marketplace ashikahmad/gitwt
```

On Claude Code older than 2.1.275, add the marketplace first: `/plugin marketplace add ashikahmad/gitwt`, then `/plugin install gitwt@gitwt`. The skill is then `/gitwt:gitwt`, and Claude also uses it whenever you work with gitwt.

**With the installer:** on a first install, when Claude Code is set up (`~/.claude` exists) and there's a terminal, the installer asks whether to add the skill to `~/.claude/skills/gitwt/` (in `$CLAUDE_CONFIG_DIR` if you set it). Updates don't ask again; they print how to add it. To add it without the question, pass `--skill`:

```bash
curl -fsSL https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh | bash -s -- --skill
```

Once it's there, installing again updates it (or leaves it as is, with a note, when you install a gitwt version from before the skill). Use the plugin or the installer, not both, or Claude Code lists the skill twice.

**By hand, or for another agent:** the skill is one file, `skills/gitwt/SKILL.md`, in the [Agent Skills](https://agentskills.io/) format that several agents read. Copy the `skills/gitwt` folder into your agent's skills folder, for Claude Code `~/.claude/skills/`.

### Claude Code's own worktrees

`claude --worktree <name>` (and subagents with `isolation: worktree`) normally make a worktree under `.claude/worktrees/`. Claude Code's `WorktreeCreate` and `WorktreeRemove` hooks can hand that to gitwt instead, so these worktrees go where [`gitwt.path`](#where-worktrees-go) says, and get your [`.worktreeinclude` files and approved setup script](#setting-up-new-worktrees). Add to `~/.claude/settings.json` (every repo) or a repo's `.claude/settings.json`:

```json
{
  "hooks": {
    "WorktreeCreate": [{ "hooks": [{ "type": "command",
      "command": "zsh -c 'source ~/.config/gitwt/gitwt.sh || exit 1; n=$(jq -er .name) || exit 1; s=$PWD; w=$(git worktree list --porcelain | sed -n \"s/^worktree //p\" | while IFS= read -r p; do [ -e \"$p\" ] && printf \"%s\\n\" \"$p\"; done); b=$(git for-each-ref --format=\"%(refname)\" refs/heads); gitwt new \"$n\" >&2; [ \"$PWD\" != \"$s\" ] || exit 1; m=$(git rev-parse --absolute-git-dir)/made-by-claude-code; if [ ! -e \"$m\" ]; then e=; while IFS= read -r p; do [ \"$PWD\" -ef \"$p\" ] && e=1; done <<< \"$w\"; [ -z \"$e\" ] || { echo \"$PWD is a worktree you made, so Claude Code does not use it. Pick another name.\" >&2; exit 1; }; if printf \"%s\\n\" \"$b\" | grep -qixF \"$(git symbolic-ref -q HEAD)\"; then : > \"$m\"; else echo new-branch > \"$m\"; fi; fi; pwd'" }] }],
    "WorktreeRemove": [{ "hooks": [{ "type": "command",
      "command": "zsh -c 'source ~/.config/gitwt/gitwt.sh || exit 1; p=$(jq -er .worktree_path) && cd \"$p\" || exit 1; m=$(git rev-parse --absolute-git-dir)/made-by-claude-code; [ -e \"$m\" ] || { echo \"$p is not a worktree Claude Code made, so it was left as is.\" >&2; exit 1; }; if grep -q new-branch \"$m\"; then gitwt remove \"$p\" --branch >&2; else gitwt remove \"$p\" >&2; fi'" }] }]
  }
}
```

- It needs `jq`. Without zsh, use `bash -c` with bash 4 or newer.
- `claude -w <name>` then runs `gitwt new <name>`: your branch of that name if you have one, else a remote's, else a new branch from the current one. Claude Code's own `worktree-<name>` branch naming no longer applies. A branch that already has a worktree of yours isn't used: the hook fails and asks for another name. The hook marks each worktree it makes (a `made-by-claude-code` file in the worktree's git folder), so `claude -w <name>` again reuses it. It tells a worktree or branch it made from one you had by checking that exact folder and branch, so subagents making worktrees at the same time don't confuse it. A branch whose name differs from yours only in case counts as yours, and is kept.
- gitwt's output goes to stderr, because Claude Code reads the worktree's path from the last line of stdout. If setup fails, the worktree is still used; if `gitwt new` fails, so does Claude Code's worktree.
- Removing touches only worktrees the hook made, and goes through `gitwt remove`, so a worktree with uncommitted changes stays, and the hook fails with gitwt's message. The branch is deleted too (`--branch`) only if the hook created it, and then only if its commits are safe elsewhere; a branch you already had is kept.
- With these hooks, Claude Code no longer copies `.worktreeinclude` files itself; gitwt does, by the same rules.

---

## Zsh tab-completion

`_gitwt` completes:

- subcommands after `gitwt `,
- for `new`: local branches that don't have a worktree yet, `--from` and `--fetch`, and one `<remote>/` per remote; after `origin/`, `origin`'s branches you don't have locally, one path part at a time. After `--from` (or in `--from=`), local branches and the `<remote>/` prefixes. Once the branch is written, only the flags you haven't used. Remote branches are never offered by their bare name: type `ori<Tab>` for `origin/`, then the path,
- for `switch`: branches that have a worktree, or worktree folders when the word starts with `/` or `~` (after `./` or `../`, any folder),
- for `remove` (and `rm`) and `move`: the same, except the main repo's; `--branch` and `--force` for `remove`, and folders for `move`'s second argument,
- for `list`: `-l`, `--long`, `-s` and `--short`,
- for `help`: the commands.

Source it after `compinit` in `~/.zshrc`; the installer adds it at the end, which is after `compinit` in most setups. A `.zshrc` the installer creates runs `compinit` first, and if an existing one doesn't seem to, the installer says how to turn it on. If `compinit` hasn't run yet when it loads (it comes later in `.zshrc`, or a plugin manager defers it), completion is turned on at the first prompt after `compinit` has run, rather than printing an error.

**bash has no completion yet.** If you'd use it, 👍 [the bash completion issue](https://github.com/ashikahmad/gitwt/issues/11); the count decides whether it gets built.

---

## Troubleshooting

Most errors end with the command to run next. This table says why each happens. Messages are shortened: `x` is the branch you named, `…` stands for paths and names.

| Message | Meaning | Fix |
|---|---|---|
| `not inside a git repo` | You ran it outside a repo | `cd` into the repo |
| `no branch or worktree named 'x'` | Nothing has that name | `gitwt list` |
| `'x' has no worktree.` | `x` is a local branch without one | `gitwt new x` to make one; `gitwt remove x --branch` to delete the branch |
| `… names a branch on 'origin', and worktrees hold local branches` | `origin/x` is the remote's branch, which has no worktree | Use `x`, or `gitwt new origin/x` |
| `… is the label 'gitwt list' shows for a detached worktree, not its name` | `(detached:…)` names nothing | Use its PATH from `gitwt list`; the next line prints the command |
| `… is inside a worktree, not its top folder` | A path must be a worktree's top folder | Use the path the next line prints |
| `not a worktree of this repo` | That folder isn't one of this repo's worktrees | `gitwt list` |
| `the worktree's folder is gone` | The folder was deleted outside git | `gitwt remove x` drops that one record |
| `worktree path already exists` | The folder is taken; the next line says by what | See [Path clashes](#path-clashes) |
| `isn't a valid branch name` | git refuses the name | Pick another name |
| `--from '…': no branch, remote branch, tag or commit by that name` | `--from` takes a local or remote branch, a tag or a commit, and nothing matched | Check the name; add `--fetch` if it's new on the remote |
| `--from is only for new branches` | `x` already exists, here or on a remote | Drop `--from`, or pick a new name |
| `no current branch to start from (you're on a detached HEAD)` | Without `--from`, a new branch starts from the current one | Add `--from <base>` |
| `'x' is on several remotes` | gitwt can't tell which remote's `x` you mean | Run one of the commands it lists, such as `gitwt new origin/x` |
| `couldn't fetch …` | `--fetch` failed, and nothing was changed | Check the network and `git remote -v` |
| `… have diverged (N and M commits)` | Your branch and the remote's each have commits the other lacks | Run one of the commands it prints |
| `… is checked out at …, N commit(s) behind …` | `--fetch` won't move a branch that's checked out somewhere | Run the `merge --ff-only` command it prints |
| `gitwt.path can't use shell variables` | The template has `$HOME` or similar | Use `~` or a full path |
| `gitwt.path must contain {slug} or {branch}` | Every worktree would get one folder | Add `{slug}` or `{branch}` |
| `gitwt.path has an unknown placeholder` | A typo such as `{rpeo}` | Use `{repo}`, `{slug}` or `{branch}` |
| `… is inside the main repo and not ignored` | The worktree shows as untracked in the main repo | Run the `.git/info/exclude` line it prints |
| `worktree added, but N file(s) listed in .worktreeinclude weren't copied` | Something blocked a copy, often a file where a folder should be | Read the `could not copy '<file>'` lines above it |
| `… is not approved, so it was skipped` | No terminal to ask on | Run `gitwt new` in a terminal, or approve in advance |
| `… is not executable, skipping it` | `.gitwt/post-create` lacks the executable bit | `chmod +x .gitwt/post-create` and commit |
| `gitwt.postCreate is set to '…', but that file doesn't exist in the new worktree` | The branch doesn't have the script | Commit it to the branch, or change `gitwt.postCreate` |
| `gitwt.postCreate is set to '…', but that file isn't executable` | Missing executable bit | `chmod +x <file>` and commit |
| `gitwt.postCreate must be a path inside the repo` | The path is absolute or uses `..` | Use a path relative to the repo root |
| `… failed. The worktree was still created.` | The setup script exited with an error | Fix it and run it by hand in the worktree |
| `that's the main repo, which can't be removed` (or `moved`) | You named the main repo, or its branch | Nothing to do |
| `that worktree has uncommitted changes or untracked files` | `remove` won't discard work | Commit or stash, or `gitwt remove x --force` if you're sure |
| `that worktree has initialised submodules` | They'd be deleted with it | `gitwt remove x --force` if you're sure |
| `removing this worktree would lose files listed in .worktreeinclude` | A listed file was changed in the worktree, or exists only there | Run the `diff` or `cp` commands it prints, then remove again; or `--force` |
| `… isn't ignored in the main repo, so a copy there could be committed` | Copying that file to the main repo would make it committable | Add it to the main repo's `.gitignore` first, or copy it somewhere else |
| `'x' has N commit(s) not in '…', which deleting it would lose` | `--branch` would lose commits (often after a squash merge), so nothing was removed | `gitwt remove x --branch --force` if you're sure; `gitwt remove x` keeps the branch |
| `that worktree has a detached HEAD, so there's no branch to delete` | `--branch` on a worktree without a branch | `gitwt remove <path>` without `--branch` |
| `that worktree is locked, so gitwt won't remove it` | It's locked with `git worktree lock` | `git worktree unlock <path>` if that's safe, then remove again |
| `another worktree is inside this one` | Removing or moving it would delete or lose the inner one | `gitwt move <inner path> <new path>` first |
| `'x' is already at: …` | `move` without a path, and it's already where `gitwt.path` puts it | Nothing to do |
| `destination already exists` | `move`'s path is taken | Pick another path |
| `… is a file, so it can't hold the destination` | Part of the `move` path is a file | Pick another path |
| `can't move a worktree into itself` | The destination is inside the worktree | Pick a path outside it |
| `is locked, so git won't move it` | It's locked with `git worktree lock` | `git worktree unlock <path>` if that's safe |
| `is on a different drive` | git can't move a worktree across drives | Remove it, then run the `git worktree add` command it prints |
| `git can't move a worktree that contains submodules` | A git limitation | Remove it, then run the `git worktree add` command it prints |

---

## Known limitations

**bash 3.2 isn't supported.** That's the version macOS ships as `/bin/bash`; there, every `gitwt` command stops with a message saying so, rather than half-working. gitwt runs in zsh or bash 4 or newer, without changing your default shell; see [What's supported](#whats-supported).

**A worktree whose path contains a newline** shows as `(stale)` in `gitwt ls`. Reading such paths needs `git worktree list -z`, which is git 2.36+; gitwt supports 2.18.

