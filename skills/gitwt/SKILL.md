---
name: gitwt
description: Use gitwt, a zsh/bash wrapper around git worktree, to create, switch to, list, move and remove worktrees by branch name, and help the user set it up (install, where worktrees go, which ignored files to copy, a setup script). Use when the user mentions gitwt, or wants a branch in its own worktree in a repo where gitwt is installed.
---

# gitwt

gitwt makes and manages git worktrees by branch name. The guide covers everything: https://ashikahmad.github.io/gitwt/docs/. Check `gitwt help` and `gitwt <command> --help` for the version you have; this file covers only what's different when an agent runs it.

## Running it

- **Load it in every command.** gitwt is a shell function, not a program. A non-interactive shell doesn't read `~/.zshrc` or `~/.bashrc`, and a copied shell environment can have the function without the variables it needs. Start each command with:

  ```bash
  source ~/.config/gitwt/gitwt.sh && gitwt ...
  ```

  If that file is missing, gitwt isn't installed: see "Setting it up". It needs zsh or bash 4+; macOS's `/bin/bash` is 3.2, so there run it with `zsh -c '...'`.
- **Its `cd` ends with your command.** `gitwt new` and `gitwt switch` `cd` into the worktree, but your next command starts in a fresh shell. Print the path in the same command, then use that full path from then on:

  ```bash
  source ~/.config/gitwt/gitwt.sh && gitwt new feature/x && pwd
  ```

  `gitwt switch <branch> && pwd` finds an existing one. `gitwt ls -s` lists branch and path, but its paths are relative to the folder that holds the main repo; `git worktree list --porcelain` gives full paths.
- **Check the exit status.** A failure exits 1, changes nothing, and ends by printing the command(s) to run instead. Read them and choose with the user; don't retry with `--force` on your own. gitwt never guesses and never asks (apart from the setup script, below), so a refusal means a choice is needed.
- **`gitwt new` can exit 1 after creating the worktree,** when copying files or the setup script fails. The worktree is there; read the warnings and tell the user.
- **No network unless `--fetch`.** Without it, remote branches are as of the last fetch. Add `--fetch` when the user wants the latest.

## Safety

- **Never approve a repo's setup script.** It runs code from the repo, and approving is the user's decision. Without a terminal, gitwt skips an unapproved script and prints the `git config gitwt.postCreateApproved ...` command that approves it. Show the user that command and let them run it; don't run it, or the script, yourself unless they ask you to.
- **`--force` loses work:** `remove --force` deletes uncommitted changes and files that exist only in that worktree; `remove --branch --force` deletes unmerged commits (gitwt prints how to get the branch back). Use it only when the user has said to, after telling them what would be lost.
- **`move`** keeps every file, but anything that saved the old full path (virtualenvs, build caches, running servers, your own notes of the path) needs updating.

## Common commands

```bash
gitwt new feature/x --from main --fetch   # new branch off the latest main
gitwt new origin/feature/x --fetch        # someone else's branch, up to date
gitwt switch feature/x                    # an existing worktree (alias: sw)
gitwt ls                                  # every worktree (-l adds changes, -s for scripts)
gitwt remove feature/x --branch           # done: remove it, and the branch if merged (alias: rm)
gitwt move feature/x                      # after git branch -m: folder follows the name (alias: mv)
```

## Setting it up

Ask what the user wants before changing anything, propose the exact commands, and run them only after they agree. Settings are git config, per repo (`git config`) or for every repo (`git config --global`).

1. **Install,** if `~/.config/gitwt/gitwt.sh` is missing. The installer edits `~/.zshrc` or `~/.bashrc`, so ask first:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh | bash
   ```

   It needs zsh or bash 4+ as the user's shell (bash 3.2 isn't supported; the installer says so and asks, or without a terminal stops). Add `-s -- --skill` after `bash` to install this skill for Claude Code too. Other ways, such as reading it first: https://ashikahmad.github.io/gitwt/docs/install/
2. **Where worktrees go:** `gitwt.path`, a template with `{repo}`, `{slug}` (branch with `/` as `-`) or `{branch}`. Default `../worktrees/{repo}/{slug}`. Ask: next to the repo, under one folder such as `~/worktrees/{repo}/{slug}`, or inside it (`.worktrees/{slug}`, which then needs ignoring); this repo only, or every repo. https://ashikahmad.github.io/gitwt/docs/where-worktrees-go/
3. **Ignored files to copy** into each new worktree, such as `.env`: a `.worktreeinclude` in the main repo's root, in gitignore syntax. Look at what the repo ignores and suggest the files a fresh checkout needs to run, never build output or dependencies. `gitwt remove` also checks these files, so it won't lose an edited `.env`.
4. **A setup script** run in each new worktree, such as installing dependencies: a committed, executable `.gitwt/post-create`, or `git config gitwt.postCreate <path in repo>` for an existing script (`""` turns setup off). Remind the user they approve it once on their next `gitwt new` in a terminal. https://ashikahmad.github.io/gitwt/docs/setting-up-new-worktrees/
5. **More than one remote:** `git config checkout.defaultRemote origin` lets `gitwt new <branch>` pick that remote's branch instead of failing with a choice.
6. **Claude Code's own worktrees** (`claude --worktree`, subagents with `isolation: worktree`) can be made by gitwt too, through `WorktreeCreate` and `WorktreeRemove` hooks in `settings.json`. They replace Claude Code's own worktree handling, so offer them only if the user wants that, and copy the tested snippet from https://ashikahmad.github.io/gitwt/docs/using-gitwt-with-ai-agents/ rather than writing your own.

Afterwards, offer to try it: `gitwt new` on a scratch branch, check the folder and copied files, then `gitwt remove <branch> --branch`.
