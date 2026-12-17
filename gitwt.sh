#!/usr/bin/env bash
# gitwt - A friendly git worktree CLI wrapper
# Source this file in your .zshrc or .bashrc:
#   source ~/.config/gitwt/gitwt.sh
#
# Everything here runs in both zsh and bash 4+. Where they differ:
# - Never index an array: zsh starts at 1, bash at 0. Loop, or use ${a[@]:0:1}.
# - Brace a variable followed by ':', as in "${b}:refs/...": zsh reads $b:r as a modifier.
# - Don't name a local after a zsh special variable (path, status, match, reply, ...):
#   `local path` empties PATH.
# - Helpers take their inputs as arguments (arrays such as rows go last). Outputs are
#   printed, or, to avoid a subshell, set in variables the comment names ("Sets the caller's
#   ..."), which the caller declares `local`. GITWT_TEST_SHELL=zsh ./run_tests.sh runs the
#   tests in zsh.
#
# Files: this one holds everything about git and worktrees, in these sections:
#   entry point · help and version · repo and worktree records · where new worktrees go
#   · naming a worktree · remotes and fetching · gitwt new (deciding, adding the worktree)
#   · setting up new worktrees · gitwt switch · gitwt remove · gitwt move · gitwt list
# lib/ holds the generic pieces, each tested on its own (test/lib_*.bats): args.sh
# (argument parsing, suggestions), text.sh (quoting, padding, tables) and paths.sh
# (paths, folders, files). lib/help.txt is the text `gitwt help` prints.

# Where gitwt.sh is (through symlinks), so it can load the rest of gitwt from lib/ next to it.
# This runs in every new shell, so it starts no processes unless gitwt.sh is a symlink.
if [[ -n "${BASH_VERSION:-}" ]]; then _GITWT_DIR="${BASH_SOURCE[0]}"; else eval '_GITWT_DIR="${(%):-%x}"'; fi
[[ "$_GITWT_DIR" == /* ]] || _GITWT_DIR="$PWD/$_GITWT_DIR"
while [[ -L "$_GITWT_DIR" ]]; do
  _gitwt_link="$(readlink "$_GITWT_DIR")"
  if [[ "$_gitwt_link" == /* ]]; then _GITWT_DIR="$_gitwt_link"; else _GITWT_DIR="${_GITWT_DIR%/*}/$_gitwt_link"; fi
done
unset _gitwt_link
_GITWT_DIR="${_GITWT_DIR%/*}"
for _gitwt_lib in args text paths; do
  # shellcheck source=/dev/null
  if [[ -f "$_GITWT_DIR/lib/$_gitwt_lib.sh" ]]; then source "$_GITWT_DIR/lib/$_gitwt_lib.sh"
  else echo "gitwt: $_GITWT_DIR/lib/$_gitwt_lib.sh is missing. Reinstall gitwt: https://ashikahmad.github.io/gitwt/docs/install/" >&2
  fi
done
unset _gitwt_lib

# -----------------------------------------------------------------------------
# MARK: - entry point
# -----------------------------------------------------------------------------

gitwt() {
  local GITWT_VERSION="0.4.0"

  # gitwt needs zsh or bash 4+. In bash 3.2 (macOS's /bin/bash), parts of it fail with
  # cryptic errors or show wrong values, so stop every command here and say so. The
  # guide, not this message, covers the ways to get a supported shell.
  if [[ -n "${BASH_VERSION:-}" ]] && (( BASH_VERSINFO[0] < 4 )); then
    echo "gitwt doesn't support bash $BASH_VERSION; it needs zsh, or bash 4 or newer." >&2
    echo "See https://ashikahmad.github.io/gitwt/docs/install/#whats-supported" >&2
    return 1
  fi

  # Some tools copy a shell's functions into another shell but skip names starting with
  # "_" (Claude Code's shell snapshots do), so gitwt arrives without its helpers. Load
  # gitwt.sh again; _GITWT_DIR may be missing too, so fall back to where install.sh puts it.
  if ! typeset -f _gitwt_list >/dev/null 2>&1; then
    local _gitwt_file="${_GITWT_DIR:-$HOME/.config/gitwt}/gitwt.sh"
    # shellcheck source=/dev/null
    [[ -f "$_gitwt_file" ]] && source "$_gitwt_file"
    if ! typeset -f _gitwt_list >/dev/null 2>&1; then
      echo "gitwt: the rest of gitwt isn't loaded, and $_gitwt_file couldn't load it. Source gitwt.sh again, or reinstall gitwt: https://ashikahmad.github.io/gitwt/docs/install/" >&2
      return 1
    fi
  fi

  # Outputs _gitwt_split_remote sets for its callers; local here so they never outlive a command
  local cmd="${1:-help}" _gitwt_remote="" _gitwt_rest=""
  (( $# > 0 )) && shift
  case "$cmd" in
    new)                  _gitwt_new     "$@" ;;
    switch|sw)            _gitwt_switch  "$@" ;;
    remove|rm)            _gitwt_remove  "$@" ;;
    move|mv)              _gitwt_move    "$@" ;;
    list|ls)              _gitwt_list    "$@" ;;
    version|--version|-v) _gitwt_version "$@" ;;
    help|--help|-h)       _gitwt_help    "$@" ;;
    *)                    _gitwt_unknown_command "$cmd" ;;
  esac
}

# -----------------------------------------------------------------------------
# MARK: - help and version
# -----------------------------------------------------------------------------

# Prints from lib/help.txt (see the comment at its top). <mode> is one of:
#   summary            what `gitwt help` prints: intro, one line per command, footer
#   command <name>     that command's block, as `gitwt <name> --help` prints it
#   usage <name>       just that block's Usage: lines
#   commands           each command's name and its aliases ("switch sw"), one per line
# A name can be an alias. Returns 1 when <name> isn't a command, or the file is missing.
_gitwt_help_text() {
  local file="$_GITWT_DIR/lib/help.txt"
  if [[ ! -f "$file" ]]; then
    echo "gitwt: $file is missing. Reinstall gitwt, or see https://ashikahmad.github.io/gitwt/docs/" >&2
    return 1
  fi
  awk -v mode="$1" -v want="${2:-}" '
    function print_block(c,   i, last) {
      last = len[c]; while (last > 0 && body[c, last] == "") last--
      for (i = 1; i <= last; i++) print body[c, i]
    }
    /^#/ { next }
    /^@/ {
      n = split(substr($0, 2), w, " "); kind = w[1]; cur = ""
      if (kind == "command") {
        cur = w[2]; cmds[++nc] = cur; aka[cur] = ""; owner[cur] = cur
        for (i = 3; i <= n; i++) { aka[cur] = aka[cur] (i > 3 ? ", " : "") w[i]; owner[w[i]] = cur }
      }
      next
    }
    kind == "intro"   { intro[++ni] = $0; next }
    kind == "footer"  { footer[++nf] = $0; next }
    kind == "command" { body[cur, ++len[cur]] = $0 }
    END {
      if (mode == "summary") {
        for (i = 1; i <= ni; i++) print intro[i]
        width = 0
        for (i = 1; i <= nc; i++) {
          c = cmds[i]; label[c] = c (aka[c] != "" ? ", " aka[c] : "")
          if (length(label[c]) > width) width = length(label[c])
        }
        for (i = 1; i <= nc; i++) { c = cmds[i]; printf "  %-" width "s   %s\n", label[c], body[c, 1] }
        for (i = 1; i <= nf; i++) print footer[i]
      } else if (mode == "commands") {
        for (i = 1; i <= nc; i++) { c = cmds[i]; s = aka[c]; gsub(/, /, " ", s); print c (s != "" ? " " s : "") }
      } else {
        if (!(want in owner)) exit 1
        c = owner[want]
        if (mode == "command") print_block(c)
        else for (i = 1; i <= len[c]; i++) if (body[c, i] ~ /^Usage:/) print body[c, i]
      }
    }
  ' "$file"
}

# The callback lib/args.sh uses: <command>'s help, or with <short>, just its usage line and
# where to find the rest. Returns 1 for anything that isn't a command.
_gitwt_usage() {
  if [[ -n "${2:-}" ]]; then
    _gitwt_help_text usage "$1" || return 1
    echo "For more: gitwt $1 --help"
  else
    _gitwt_help_text command "$1"
  fi
}

_gitwt_unknown_command() {
  local line close list=""
  local -a names
  names=()
  # One line per command, its name then its aliases: "switch sw"
  while IFS= read -r line; do
    names+=("${line%% *}")
    if [[ "$line" == *" "* ]]; then list="${list:+$list, }${line%% *} (${line#* })"
    else list="${list:+$list, }$line"
    fi
  done < <(_gitwt_help_text commands)
  close="$(_gitwt_closest "$1" "${names[@]}")"
  echo "Error: unknown command '$1'." >&2
  [[ -n "$close" ]] && echo "Did you mean: gitwt $close" >&2
  echo "Commands: $list" >&2
  return 1
}

_gitwt_version() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args version 0 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  echo "gitwt $GITWT_VERSION"
}

_gitwt_help() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args help 1 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  if (( ${#pos[@]} > 0 )); then
    set -- "${pos[@]}"
    _gitwt_usage "$1" || _gitwt_unknown_command "$1"
    return
  fi
  _gitwt_help_text summary
}

# -----------------------------------------------------------------------------
# MARK: - repo and worktree records
# -----------------------------------------------------------------------------

# Fails unless the current folder is inside a git repo.
_gitwt_require_repo() {
  git rev-parse --git-dir >/dev/null 2>&1 && return 0
  echo "Error: not inside a git repo." >&2
  return 1
}

_gitwt_main_repo_root() {
  # Always returns the main repo root, whether called from main or a worktree
  git worktree list --porcelain 2>/dev/null \
    | awk 'NR==1 { sub(/^worktree /, ""); print; exit }'
}

# A worktree row's fields are joined by the unit separator, a control character no real
# path contains, so paths with tabs or spaces survive.
_GITWT_US=$'\037'

# Reads `git worktree list --porcelain` once into the caller's `rows` array and `main_root`.
# Each row is label (what `list` shows), path, kind (branch, detached, stale or bare), HEAD
# commit, lock state (`locked` or empty) and branch (also kept for a stale worktree; empty
# when detached or bare), joined by $_GITWT_US.
_gitwt_read_worktrees() {
  local line wt="" head="" branch="" kind="" locked="" us="$_GITWT_US"
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt="${line#worktree }"; [[ -z "$main_root" ]] && main_root="$wt" ;;
      "HEAD "*)     head="${line#HEAD }" ;;
      "branch "*)   branch="${line#branch refs/heads/}" ;;
      "bare")       kind="bare" ;;
      "locked"*)    locked="locked" ;;
      "")
        if [[ -n "$wt" ]]; then
          if [[ ! -d "$wt" ]]; then rows+=("(stale)$us$wt${us}stale$us$head$us$locked$us$branch")
          elif [[ "$kind" == bare ]]; then rows+=("(bare)$us$wt${us}bare$us$us$locked$us")
          elif [[ -n "$branch" ]]; then rows+=("$branch$us$wt${us}branch$us$head$us$locked$us$branch")
          else rows+=("(detached:${head:0:7})$us$wt${us}detached$us$head$us$locked$us")
          fi
        fi
        wt=""; head=""; branch=""; kind=""; locked="" ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
}

# Sets the caller's `f_label`, `f_path`, `f_kind`, `f_head`, `f_locked` and `f_branch` from
# a row.
_gitwt_row_fields() {
  local rest="$1" us="$_GITWT_US"
  f_label="${rest%%"$us"*}";  rest="${rest#*"$us"}"
  f_path="${rest%%"$us"*}";   rest="${rest#*"$us"}"
  f_kind="${rest%%"$us"*}";   rest="${rest#*"$us"}"
  f_head="${rest%%"$us"*}";   rest="${rest#*"$us"}"
  f_locked="${rest%%"$us"*}"; f_branch="${rest#*"$us"}"
}

# Sets the caller's `current` to the worktree you're in: the deepest one containing the
# current folder. Sets a variable rather than printing, to avoid a subshell.
_gitwt_current_worktree() {
  local here="$PWD" here_physical entry f_label f_path f_kind f_head f_locked f_branch
  current=""
  here_physical="$(pwd -P)"
  for entry in "$@"; do
    _gitwt_row_fields "$entry"
    if [[ "$here" == "$f_path" || "$here" == "$f_path/"* || "$here_physical" == "$f_path" || "$here_physical" == "$f_path/"* ]]; then
      (( ${#f_path} > ${#current} )) && current="$f_path"
    fi
  done
  return 0
}

# Prints the path of a worktree record for local <branch>, live or stale, or nothing.
_gitwt_record_of_branch() {
  git worktree list --porcelain 2>/dev/null | GITWT_TARGET="refs/heads/$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^branch /   { if (substr($0, 8) == target) { print path; exit } }
  '
}

# Prints the branch checked out at a registered worktree path (empty if detached).
# Returns 1 if this repo has no worktree at that path.
_gitwt_worktree_owner() {
  local target="$1" line wt=""

  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt="${line#worktree }" ;;
      "branch "*)   [[ "$wt" == "$target" ]] && { echo "${line#branch refs/heads/}"; return 0; } ;;
      "detached")   [[ "$wt" == "$target" ]] && return 0 ;;
    esac
  done < <(git worktree list --porcelain)

  return 1
}

# Whether the worktree registered at <path> is locked.
_gitwt_is_locked() {
  # ENVIRON, not -v: awk -v would expand backslashes in the path
  git worktree list --porcelain | GITWT_TARGET="$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^locked/    { if (path == target) found = 1 }
    END          { exit !found }
  '
}

# -----------------------------------------------------------------------------
# MARK: - where new worktrees go
# -----------------------------------------------------------------------------

# Flattens a branch name into one folder name, e.g. fix/a/b → fix-a-b
_gitwt_branch_slug() {
  echo "${1//\//-}"
}

# Generates the target path for new worktrees from the `gitwt.path` git config
# template, falling back to the default layout when it isn't set
_gitwt_generate_path() {
  local branch="$1"   # e.g. fix/checkin-timeout-issue-103

  local main_root
  main_root="$(_gitwt_main_repo_root)" || { echo "Error: not inside a git repo." >&2; return 1; }

  # --type=path expands a leading ~; exit status 1 means the key isn't set
  local template rc=0
  template="$(git config --type=path --get gitwt.path 2>/dev/null)" || rc=$?
  if (( rc == 1 )); then
    template="../worktrees/{repo}/{slug}"
  elif (( rc != 0 )); then
    echo "Error: could not read gitwt.path. Check its value with: git config --get gitwt.path" >&2
    return 1
  fi

  # Git doesn't expand shell variables, so '$HOME/wts' would become a folder named '$HOME'
  if [[ "$template" == *'$'* ]]; then
    echo "Error: gitwt.path can't use shell variables such as \$HOME: '$template'. Use ~ for your home folder, or write the full path." >&2
    return 1
  fi

  if [[ "$template" != *\{slug\}* && "$template" != *\{branch\}* ]]; then
    echo "Error: gitwt.path must contain {slug} or {branch}, otherwise every worktree gets the same path: '$template'" >&2
    return 1
  fi

  local leftover="$template"
  leftover=${leftover//\{repo\}/}
  leftover=${leftover//\{slug\}/}
  leftover=${leftover//\{branch\}/}
  if [[ "$leftover" == *\{*\}* ]]; then
    echo "Error: gitwt.path has an unknown placeholder: '$template'. Available: {repo}, {slug}, {branch}" >&2
    return 1
  fi

  local repo_name slug
  repo_name="$(basename "$main_root")"
  slug="$(_gitwt_branch_slug "$branch")"

  local resolved="$template"
  resolved=${resolved//\{repo\}/"$repo_name"}
  resolved=${resolved//\{slug\}/"$slug"}
  resolved=${resolved//\{branch\}/"$branch"}

  [[ "$resolved" == /* ]] || resolved="$main_root/$resolved"
  _gitwt_normalize_path "$resolved"
}

# Says what already occupies the path a new worktree needs
_gitwt_explain_existing_path() {
  local branch="$1" worktree_path="$2"

  echo "Error: worktree path already exists: $worktree_path" >&2

  # git records physical paths, and the configured path may go through a symlink
  local physical owner
  physical="$(cd "$worktree_path" && pwd -P)"

  if owner="$(_gitwt_worktree_owner "$physical")"; then
    if [[ -n "$owner" ]]; then
      echo "It belongs to branch '$owner', and '$branch' maps to the same folder." >&2
      echo "Tip: rename one of the branches, or keep slashes in folder names by using {branch} in gitwt.path." >&2
    else
      echo "It's a worktree with a detached HEAD, and '$branch' maps to the same folder." >&2
      echo "Tip: remove it with: gitwt remove $(_gitwt_shq "$worktree_path")" >&2
      echo "Or rename '$branch'." >&2
    fi
    return 0
  fi

  if [[ -e "$worktree_path/.git" ]]; then
    local other_repo
    other_repo="$(cd "$worktree_path" && _gitwt_main_repo_root)"
    if [[ -n "$other_repo" ]]; then
      echo "It's a checkout of another repo: $other_repo" >&2
      echo "Tip: repos with the same folder name, or a gitwt.path without {repo}, map to the same place. Set a different gitwt.path in one of them." >&2
      return 0
    fi
  fi

  echo "It isn't a worktree of this repo." >&2
  echo "Tip: move it out of the way, or run 'gitwt list' to see all registered worktrees." >&2
}

# A worktree inside the main repo or another worktree shows up there as untracked unless it's
# ignored (MV-7). Notes the deepest one that contains <worktree path>.
_gitwt_note_if_untracked_in_repo() {
  local worktree_path="$1" main_root="" top="" rel entry f_label f_path f_kind f_head f_locked f_branch
  local -a rows
  rows=()
  _gitwt_read_worktrees
  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == stale || "$f_kind" == bare ]] && continue
    if [[ "$worktree_path" == "$f_path/"* ]] && (( ${#f_path} > ${#top} )); then top="$f_path"; fi
  done
  [[ -n "$top" ]] || return 0
  git -C "$top" check-ignore -q "$worktree_path" && return 0

  rel="${worktree_path#"$top/"}"
  if [[ "$top" == "$main_root" ]]; then
    echo "Note: $rel is inside the main repo and not ignored, so it shows as untracked there." >&2
  else
    echo "Note: it's inside the worktree at $top and not ignored, so $rel shows as untracked there." >&2
  fi
  echo "To hide it on this machine, run in the main repo: echo '${rel%%/*}/' >> .git/info/exclude" >&2
}

# -----------------------------------------------------------------------------
# MARK: - naming a worktree: <target>
# -----------------------------------------------------------------------------

# Finds the worktree <target> names, for <command> (switch, remove or move). On success sets
# the caller's t_path, t_branch (empty when detached), t_kind (branch, detached or stale),
# t_locked (`locked` or empty), t_main (1 for the main repo), t_root (the main repo's path)
# and t_nested (another worktree inside this one's folder, or empty; RM-17, MV-15). A stale
# worktree is only returned to `remove`. On failure prints why and what to
# run instead, and returns 1.
_gitwt_resolve_target() {
  local cmd="$1" target="$2"
  local main_root="" entry f_label f_path f_kind f_head f_locked f_branch found=""
  local -a rows
  rows=()
  _gitwt_read_worktrees
  t_path="" t_branch="" t_kind="" t_locked="" t_main=0 t_root="$main_root"

  if _gitwt_is_path "$target"; then
    local want want_gone=""
    want="$(_gitwt_abs_path "$target")"
    # A gone folder (a stale worktree's) can't match by -ef, so it's compared through its
    # parent: /tmp/x still names a record kept as /private/tmp/x
    [[ -e "$want" ]] || want_gone="$(_gitwt_physical_of_gone "$want")"
    for entry in "${rows[@]}"; do
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == bare ]] && continue
      # -ef compares the files themselves, so a symlinked spelling still matches
      if [[ "$f_path" == "$want" || "$want" -ef "$f_path" ]]; then found="$entry"; break; fi
      if [[ -n "$want_gone" && "$f_kind" == stale \
        && "$(_gitwt_physical_of_gone "$f_path")" == "$want_gone" ]]; then found="$entry"; break; fi
    done
    if [[ -z "$found" ]]; then
      _gitwt_explain_not_a_worktree "$cmd" "$target" "$want" "${rows[@]}"
      return 1
    fi
  else
    for entry in "${rows[@]}"; do
      _gitwt_row_fields "$entry"
      if [[ ( "$f_kind" == branch || "$f_kind" == stale ) && "$f_branch" == "$target" ]]; then
        found="$entry"; break
      fi
    done
    [[ -n "$found" ]] || { _gitwt_explain_no_worktree "$cmd" "$target" "${rows[@]}"; return 1; }
  fi

  _gitwt_row_fields "$found"
  t_path="$f_path" t_kind="$f_kind" t_locked="$f_locked" t_branch="$f_branch" t_nested=""
  [[ "$f_path" == "$main_root" ]] && t_main=1
  if [[ "$t_kind" != stale ]] && (( ! t_main )); then
    for entry in "${rows[@]}"; do
      _gitwt_row_fields "$entry"
      if [[ "$f_kind" != stale && "$f_path" == "$t_path/"* ]]; then t_nested="$f_path"; break; fi
    done
  fi

  if [[ "$t_kind" == stale && "$cmd" != remove ]]; then
    echo "Error: the worktree's folder is gone: $t_path" >&2
    echo "To drop that record: gitwt remove $(_gitwt_shq "${t_branch:-$t_path}")" >&2
    return 1
  fi
  return 0
}

# _gitwt_explain_not_a_worktree <command> <target> <want> <row>...
# Explains why path <target> (absolute: <want>) names none of the worktree <row>s: it's
# inside one, not its top folder (TGT-3), or in none (TGT-5).
_gitwt_explain_not_a_worktree() {
  local cmd="$1" target="$2" want="$3" want_phys row_phys inside="" inside_len=0
  local entry f_label f_path f_kind f_head f_locked f_branch
  shift 3
  want_phys="$(_gitwt_physical "$want")"
  if [[ -n "$want_phys" ]]; then
    for entry in "$@"; do
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == bare ]] && continue
      row_phys="$(_gitwt_physical "$f_path")"
      if [[ -n "$row_phys" && "$want_phys" == "$row_phys/"* ]] && (( ${#row_phys} > inside_len )); then
        inside="$f_path" inside_len=${#row_phys}
      fi
    done
  fi
  if [[ -n "$inside" ]]; then
    echo "Error: $target is inside a worktree, not its top folder: $inside" >&2
    echo "To name the whole worktree: gitwt $cmd $(_gitwt_shq "$inside")" >&2
  else
    echo "Error: not a worktree of this repo: $want" >&2
    echo "To see them all: gitwt list" >&2
  fi
}

# _gitwt_explain_no_worktree <command> <target> <row>...
# Explains why branch-like <target> names none of the worktree <row>s, for <command>
# (TGT-6 to TGT-9, TGT-11).
_gitwt_explain_no_worktree() {
  local cmd="$1" target="$2" q entry f_label f_path f_kind f_head f_locked f_branch
  shift 2
  q="$(_gitwt_shq "$target")"

  # The label `list` shows for a detached worktree
  local sha="${target#"(detached:"}"
  sha="${sha%")"}"
  if [[ "$target" == "(detached:"*")" && -n "$sha" && "$sha" != *[!0-9a-f]* ]]; then
    for entry in "$@"; do
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == detached && "$f_head" == "$sha"* ]] || continue
      echo "Error: '$target' is the label 'gitwt list' shows for a detached worktree, not its name." >&2
      echo "To name it by its path: gitwt $cmd $(_gitwt_shq "$f_path")" >&2
      return 0
    done
  fi

  if git show-ref --verify --quiet "refs/heads/$target"; then
    echo "Error: '$target' has no worktree." >&2
    if [[ "$cmd" == remove ]]; then echo "To delete the branch: gitwt remove $q --branch" >&2
    else echo "To make one: gitwt new $q" >&2
    fi
    return 0
  fi

  # <remote>/<x>: worktrees hold local branches
  if _gitwt_split_remote "$target" && [[ -n "$_gitwt_rest" ]]; then
    local rest="$_gitwt_rest" has_wt=0
    echo "Error: '$target' names a branch on '$_gitwt_remote', and worktrees hold local branches." >&2
    for entry in "$@"; do
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == branch && "$f_branch" == "$rest" ]] && has_wt=1
    done
    if (( has_wt )); then
      echo "For your local '$rest': gitwt $cmd $(_gitwt_shq "$rest")" >&2
    elif [[ "$cmd" == switch ]]; then
      echo "To make a worktree for it: gitwt new $q" >&2
    fi
    return 0
  fi

  if [[ -n "$(git for-each-ref --format='%(refname)' "refs/remotes/*/$target" 2>/dev/null | grep -v '/HEAD$' | head -1)" ]]; then
    echo "Error: '$target' isn't a local branch, so it has no worktree; it's only on a remote." >&2
    [[ "$cmd" == switch ]] && echo "To work on it: gitwt new $q" >&2
    return 0
  fi

  echo "Error: no branch or worktree named '$target'." >&2
  echo "To see them all: gitwt list" >&2
}

# -----------------------------------------------------------------------------
# MARK: - remotes and fetching
# -----------------------------------------------------------------------------

# If <name> starts with a configured remote's name and a slash, sets _gitwt_remote and
# _gitwt_rest (the part after the slash) and returns 0. The longest remote name wins.
# gitwt() declares both local, so they're gone once the command ends.
_gitwt_split_remote() {
  local r best=""
  _gitwt_remote="" _gitwt_rest=""
  while IFS= read -r r; do
    [[ -n "$r" && "$1" == "$r/"* && ${#r} -gt ${#best} ]] && best="$r"
  done < <(git remote 2>/dev/null)
  [[ -n "$best" ]] || return 1
  _gitwt_remote="$best" _gitwt_rest="${1#"$best/"}"
}

# Prints the remote --fetch contacts when nothing else names one: checkout.defaultRemote if
# set; else the only remote; else origin if it exists; else nothing.
_gitwt_fetch_remote() {
  local r count=0 only="" has_origin=0 default
  default="$(git config --get checkout.defaultRemote 2>/dev/null)"
  while IFS= read -r r; do
    [[ -n "$r" ]] || continue
    count=$((count + 1)); only="$r"
    [[ "$r" == origin ]] && has_origin=1
    [[ -n "$default" && "$r" == "$default" ]] && { printf '%s\n' "$r"; return 0; }
  done < <(git remote 2>/dev/null)
  if (( count == 1 )); then printf '%s\n' "$only"
  elif (( has_origin )); then echo origin
  fi
  return 0
}

# Prints, one per line, the configured remotes that have a known branch <name>
# (refs/remotes/<remote>/<name>).
_gitwt_remotes_having() {
  local r
  while IFS= read -r r; do
    [[ -n "$r" ]] && git show-ref --verify --quiet "refs/remotes/$r/$1" && printf '%s\n' "$r"
  done < <(git remote 2>/dev/null)
  return 0
}

# Sets the caller's `up_remote` and `up_ref` to local <branch>'s upstream, when it tracks a
# remote branch (refs/remotes/...), whether or not that ref still exists. Returns 1 when it
# has no upstream or tracks a local branch. In a single-branch clone, git can't map the
# upstream to a ref (the fetch config doesn't cover it), so it's built the way gitwt fetches a
# branch by name: refs/remotes/<remote>/<branch> (NEW-46).
_gitwt_remote_upstream() {
  local merge
  up_ref="$(git for-each-ref --format='%(upstream)' "refs/heads/$1" 2>/dev/null)"
  up_remote="$(git config --get "branch.$1.remote" 2>/dev/null)"
  [[ -n "$up_remote" && "$up_remote" != "." ]] || return 1
  if [[ -z "$up_ref" ]]; then
    merge="$(git config --get "branch.$1.merge" 2>/dev/null)"
    [[ "$merge" == refs/heads/* ]] && up_ref="refs/remotes/$up_remote/${merge#refs/heads/}"
  fi
  [[ "$up_ref" == refs/remotes/* ]]
}

# Makes local <branch> track <remote>/<name>. Written to the config directly, since git
# refuses --track for a remote branch its fetch config doesn't cover (a single-branch clone).
_gitwt_set_upstream() {
  local branch="$1" rname="$2" r
  _gitwt_split_remote "$rname" || return 1
  git config "branch.$branch.remote" "$_gitwt_remote" \
    && git config "branch.$branch.merge" "refs/heads/$_gitwt_rest"
}

# Sets the caller's `ahead` and `behind`: commits in <a> not in <b>, and in <b> not in <a>.
_gitwt_ahead_behind() {
  local counts
  counts="$(git rev-list --left-right --count "$1...$2" 2>/dev/null)" || { ahead=0; behind=0; return 1; }
  ahead="${counts%%[[:space:]]*}"; behind="${counts##*[[:space:]]}"
}

# Fetches <remote> with --prune. Each <branch> after it is also fetched by name when the
# remote's fetch config doesn't cover every branch (a single-branch or shallow clone), so
# whether it exists there is known for sure. Fails with git's error.
_gitwt_fetch() {
  local remote="$1" b out
  shift
  echo "Fetching '$remote'..."
  if ! git fetch --prune "$remote"; then
    echo "Error: couldn't fetch '$remote'; nothing was changed." >&2
    return 1
  fi
  git config --get-all "remote.$remote.fetch" 2>/dev/null | grep -q 'refs/heads/\*' && return 0
  for b in "$@"; do
    if ! out="$(git fetch "$remote" "+refs/heads/${b}:refs/remotes/$remote/$b" 2>&1)"; then
      if [[ "$out" == *"couldn't find remote ref"* ]]; then
        git update-ref -d "refs/remotes/$remote/$b" 2>/dev/null
      else
        printf '%s\n' "$out" >&2
        echo "Error: couldn't fetch '$b' from '$remote'." >&2
        return 1
      fi
    fi
  done
}

# _gitwt_fetch_tag <remote> <tag> <new branch>
# Fetches tag <tag> by name from <remote>, since a plain fetch skips tags no branch reaches
# and keeps an old copy of one that moved. Returns 0 when it's there now, 1 after an error
# (naming how to start <new branch> from your copy), and 2 when the remote doesn't have it.
_gitwt_fetch_tag() {
  local remote="$1" tag="$2" branch="$3" out
  if out="$(git fetch "$remote" "refs/tags/${tag}:refs/tags/$tag" 2>&1)"; then return 0; fi
  [[ "$out" == *"couldn't find remote ref"* ]] && return 2
  if [[ "$out" == *"would clobber existing tag"* || "$out" == *"rejected"* ]]; then
    echo "Error: tag '$tag' on '$remote' differs from yours." >&2
    echo "To take the remote's: git fetch $remote --force tag $(_gitwt_shq "$tag")" >&2
    echo "To keep yours: gitwt new $(_gitwt_shq "$branch") --from $(_gitwt_shq "$tag")" >&2
  else
    printf '%s\n' "$out" >&2
    echo "Error: couldn't fetch tag '$tag' from '$remote'." >&2
  fi
  return 1
}

# -----------------------------------------------------------------------------
# MARK: - gitwt new: deciding
# -----------------------------------------------------------------------------

_gitwt_new() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args new 1 --fetch --from= -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  local branch="${1:-}" from="${opts[from]:-}" fetch="${opts[fetch]:-0}"

  if [[ -z "$branch" ]]; then
    _gitwt_usage_error new "gitwt new needs a branch."
    return 1
  fi
  _gitwt_require_repo || return 1

  local q
  q="$(_gitwt_shq "$branch")"
  _gitwt_check_branch_name "$branch" || return 1

  local form x="$branch" remote="" base_ref="" base_kind="" base_remote="" base_rest=""
  local base_name="" cur="" fetched=" " r
  local -a known
  known=()
  _gitwt_new_classify "$branch" "$from" || return 1
  if [[ "$form" == bare ]]; then
    _gitwt_new_prepare_bare "$branch" "$from" "$fetch" || return 1
  fi
  if (( fetch )); then
    _gitwt_new_fetch_all "$form" "$branch" "$x" "$remote" "$from" "$cur" \
      "$base_kind" "$base_ref" "$base_remote" "$base_rest" "${known[@]}" || return 1
  fi

  case "$form" in
    local)  _gitwt_new_local "$branch" "$fetch" ;;
    remote) _gitwt_new_remote "$remote" "$x" "$fetch" "$fetched" ;;
    bare)   _gitwt_new_bare "$branch" "$fetch" "$fetched" "$cur" "$from" \
              "$base_kind" "$base_ref" "$base_name" "$base_remote" "$base_rest" "${known[@]}" ;;
  esac
}

# _gitwt_new_classify <branch> <from>
# Sets the caller's `form` from what <branch> names: `local`, your local branch; else
# `remote`, in the <remote>/<x> form, that remote's branch x (setting the caller's `remote`
# and `x`); else `bare`, a remote's branch or a new one. Fails on --from with an existing
# branch (NEW-6, NEW-21) or <remote>/HEAD (NEW-24).
_gitwt_new_classify() {
  local branch="$1" from="$2" q
  q="$(_gitwt_shq "$branch")"
  if git show-ref --verify --quiet "refs/heads/$branch"; then
    form=local
    if [[ -n "$from" ]]; then
      echo "Error: '$branch' already exists, and --from is only for new branches." >&2
      echo "To use it: gitwt new $q" >&2
      return 1
    fi
    _gitwt_note_local_shadows "$branch"
  elif _gitwt_split_remote "$branch"; then
    form=remote remote="$_gitwt_remote" x="$_gitwt_rest"
    if [[ "$x" == HEAD ]]; then
      echo "Error: '$branch' isn't a branch. Name the branch: gitwt new $remote/<branch>" >&2
      return 1
    fi
    _gitwt_check_branch_name "$x" || return 1
    if [[ -n "$from" ]]; then
      echo "Error: --from is only for new branches, and '$branch' isn't new." >&2
      echo "To work on it: gitwt new $q" >&2
      return 1
    fi
  else
    form=bare
  fi
}

# _gitwt_new_prepare_bare <branch> <from> <fetch: 0 or 1>
# For a bare name, the checks a fetch can't change (ALL-12) and the base of a new branch:
# sets the caller's `known` (the remotes that have <branch>), base_* and base_name (from
# <from>, through _gitwt_new_base) or `cur` (the current branch).
_gitwt_new_prepare_bare() {
  local branch="$1" from="$2" fetch="$3" r
  known=()
  while IFS= read -r r; do [[ -n "$r" ]] && known+=("$r"); done < <(_gitwt_remotes_having "$branch")
  if [[ -n "$from" ]]; then
    if (( ${#known[@]} > 0 && ! fetch )); then
      _gitwt_new_explain_exists "$branch" "${known[@]:0:1}" 0
      return 1
    fi
    _gitwt_new_base "$from" "$fetch" || return 1
    base_name="$from"
  else
    # Empty on a detached HEAD, which _gitwt_new_bare reports once it knows nothing tracks
    cur="$(git symbolic-ref --short -q HEAD 2>/dev/null)"
  fi
  return 0
}

# _gitwt_new_fetch_all <form> <branch> <x> <remote> <from> <current branch> <base kind>
#   <base ref> <base remote> <base rest> <known remote>...
# --fetch: fetches each remote involved once (NEW-40 to NEW-46), then a --from tag by name
# (NEW-37). Sets the caller's `fetched` to the fetched remotes (" origin up "), and its
# `base_kind` and `base_ref` once a --from that wasn't here turns out to be a tag or a commit.
# The arguments are as _gitwt_new_classify, _gitwt_new_prepare_bare and _gitwt_new_base set them.
_gitwt_new_fetch_all() {
  local form="$1" branch="$2" x="$3" remote="$4" from="$5" cur="$6"
  local base_remote="$9" base_rest="${10}"
  base_kind="$7" base_ref="$8"
  shift 10
  local -a remotes names known
  local up_ref up_remote fr="" r bb=""
  known=("$@")
  remotes=(); names=("$x")
  case "$form" in
    local)
      if _gitwt_remote_upstream "$branch"; then
        remotes=("$up_remote"); names=("${up_ref#refs/remotes/"$up_remote"/}")
      fi ;;
    remote)
      remotes=("$remote") ;;
    bare)
      fr="$(_gitwt_fetch_remote)"
      if [[ -z "$fr" ]] && (( ${#known[@]} == 0 )); then
        _gitwt_new_explain_no_fetch_remote "$branch"
        return 1
      fi
      [[ -n "$fr" ]] && remotes+=("$fr")
      remotes+=("${known[@]}")
      [[ "$base_kind" == local ]] && bb="${base_ref#refs/heads/}"
      [[ -z "$from" ]] && bb="$cur"
      if [[ -n "$bb" ]] && _gitwt_remote_upstream "$bb"; then
        remotes+=("$up_remote"); names+=("${up_ref#refs/remotes/"$up_remote"/}")
      fi
      if [[ "$base_kind" == remote ]]; then
        remotes+=("$base_remote"); names+=("$base_rest")
      fi ;;
  esac
  for r in "${remotes[@]}"; do
    [[ "$fetched" == *" $r "* ]] && continue
    _gitwt_fetch "$r" "${names[@]}" || return 1
    fetched+="$r "
  done
  if [[ "$base_kind" == tag || "$base_kind" == fetch-tag ]]; then
    _gitwt_new_fetch_base_tag "$fr" "$from" "$base_kind" "$branch" || return 1
  fi
}

# _gitwt_new_fetch_base_tag <fetch remote> <tag> <base kind: tag, or fetch-tag if not here>
#   <new branch>
# NEW-37: fetches --from's <tag> by name from <fetch remote>. A tag only you have is used,
# with a note. A name that isn't a tag anywhere may be a commit the fetch just brought: then it's
# used as one (NEW-30). Otherwise it fails. Sets the caller's `base_kind`, and `base_ref` for a
# commit.
_gitwt_new_fetch_base_tag() {
  local fr="$1" from="$2" had_tag=0 rc=0 sha
  [[ "$3" == tag ]] && had_tag=1
  if [[ -n "$fr" ]]; then
    _gitwt_fetch_tag "$fr" "$from" "$4" || rc=$?
  else
    rc=2
  fi
  if (( rc == 1 )); then return 1
  elif (( rc == 2 )); then
    if (( had_tag )); then
      if [[ -n "$fr" ]]; then
        echo "Note: '$fr' doesn't have tag '$from'; using yours." >&2
      else
        echo "Note: no remote to fetch tag '$from' from; using yours." >&2
      fi
    elif sha="$(git rev-parse --verify --quiet "$from^{commit}" 2>/dev/null)"; then
      base_kind=commit base_ref="$sha"
      return 0
    else
      echo "Error: --from '$from': no branch, remote branch, tag or commit by that name${fr:+, here or on '$fr'}." >&2
      return 1
    fi
  fi
  base_kind=tag
}

# Fails, with git's reason, unless <name> is a valid branch name (NEW-49).
_gitwt_check_branch_name() {
  local out
  out="$(git check-ref-format --branch "$1" 2>&1)" && return 0
  echo "Error: '$1' isn't a valid branch name: ${out#fatal: }" >&2
  return 1
}

# NEW-22: when local branch <name> is also a known remote branch's <remote>/<x>, notes that
# the local one is used.
_gitwt_note_local_shadows() {
  _gitwt_split_remote "$1" && git show-ref --verify --quiet "refs/remotes/$1" || return 0
  echo "Note: using your local branch '$1', not the remote's '$_gitwt_rest'. To reach the remote's, rename yours: git branch -m $(_gitwt_shq "$1") <new-name>" >&2
}

# Resolves `--from <base>` in the order local branch, <remote>/<branch>, tag, commit. Sets the
# caller's base_ref, base_kind (local, remote, tag, commit, or fetch-tag when it's only worth
# looking for as a tag on the remote), base_remote and base_rest (for remote). <fetching> is 1
# with --fetch, when a remote branch or tag that isn't known yet may still turn up.
_gitwt_new_base() {
  local b="$1" fetching="$2" sha r
  local -a on
  base_ref="" base_kind="" base_remote="" base_rest=""
  if git show-ref --verify --quiet "refs/heads/$b"; then
    base_ref="refs/heads/$b" base_kind=local
    _gitwt_note_local_shadows "$b"
    return 0
  fi
  if _gitwt_split_remote "$b"; then
    base_remote="$_gitwt_remote" base_rest="$_gitwt_rest" base_kind=remote base_ref="refs/remotes/$b"
    if [[ "$base_rest" == HEAD ]]; then
      echo "Error: '$b' isn't a branch. Name the branch: --from $base_remote/<branch>" >&2
      return 1
    fi
    if (( ! fetching )) && ! git show-ref --verify --quiet "$base_ref"; then
      echo "Error: '$base_rest' is not on '$base_remote' as of your last fetch." >&2
      echo "To fetch first: add --fetch" >&2
      return 1
    fi
    return 0
  fi
  if git show-ref --verify --quiet "refs/tags/$b"; then
    base_ref="refs/tags/$b" base_kind=tag
    return 0
  fi
  if sha="$(git rev-parse --verify --quiet "$b^{commit}" 2>/dev/null)"; then
    base_ref="$sha" base_kind=commit
    return 0
  fi
  on=()
  while IFS= read -r r; do [[ -n "$r" ]] && on+=("$r"); done < <(_gitwt_remotes_having "$b")
  if (( ${#on[@]} > 0 )); then
    echo "Error: there's no local branch '$b'; '${on[@]:0:1}' has one." >&2
    for r in "${on[@]}"; do
      echo "To start from it: --from $r/$(_gitwt_shq "$b")$( (( fetching )) && echo " --fetch")" >&2
    done
    return 1
  fi
  if (( fetching )); then
    base_kind=fetch-tag base_ref="refs/tags/$b"
    return 0
  fi
  echo "Error: --from '$b': no branch, remote branch, tag or commit by that name." >&2
  return 1
}

# NEW-1 to NEW-5: <branch> is a local branch.
_gitwt_new_local() {
  local branch="$1" fetch="$2" record up_ref up_remote r
  if (( fetch )); then
    if _gitwt_remote_upstream "$branch"; then
      if git show-ref --verify --quiet "$up_ref"; then
        _gitwt_new_match_remote "$branch" "$up_ref" "${up_ref#refs/remotes/}" 0
        return
      fi
      echo "Note: '${up_ref#refs/remotes/}' no longer exists; using your local '$branch'." >&2
    else
      echo "Note: '$branch' has no remote upstream, so nothing was fetched." >&2
      r="$(_gitwt_remotes_having "$branch" | head -1)"
      [[ -n "$r" ]] && echo "To track it: git branch -u $r/$(_gitwt_shq "$branch") $(_gitwt_shq "$branch")" >&2
    fi
  fi
  record="$(_gitwt_record_of_branch "$branch")"
  if [[ -n "$record" && -d "$record" ]]; then
    _gitwt_new_switch "$branch" "$record"
    return
  fi
  _gitwt_new_existing "$branch" "" "" "" "$record"
}

# NEW-11 to NEW-20: <remote>/<x>.
_gitwt_new_remote() {
  local remote="$1" x="$2" fetch="$3" fetched="$4" rref="refs/remotes/$1/$2" up_ref up_remote q
  q="$(_gitwt_shq "$remote/$x")"
  if ! git show-ref --verify --quiet "$rref"; then
    if (( fetch )); then
      echo "Error: '$remote' has no branch '$x'." >&2
    else
      echo "Error: '$x' is not on '$remote' as of your last fetch." >&2
      echo "To fetch first: gitwt new $q --fetch" >&2
    fi
    return 1
  fi
  if ! git show-ref --verify --quiet "refs/heads/$x"; then
    local stale=1
    [[ "$fetched" == *" $remote "* ]] && stale=0
    _gitwt_new_track "$x" "$remote/$x" "$stale"
    return
  fi
  up_ref="$(git for-each-ref --format='%(upstream)' "refs/heads/$x" 2>/dev/null)"
  if [[ -n "$up_ref" && "$up_ref" != "$rref" ]]; then
    local up_name="'${up_ref#refs/remotes/}'"
    [[ "$up_ref" == refs/heads/* ]] && up_name="your local '${up_ref#refs/heads/}'"
    echo "Error: your '$x' tracks $up_name, not '$remote/$x'." >&2
    echo "For your local '$x': gitwt new $(_gitwt_shq "$x")" >&2
    return 1
  fi
  local set_upstream=0
  [[ -z "$up_ref" ]] && set_upstream=1
  _gitwt_new_match_remote "$x" "$rref" "$remote/$x" "$set_upstream"
}

# _gitwt_new_bare <branch> <fetch: 0 or 1> <fetched remotes> <current branch> <from>
#   <base kind> <base ref> <base name> <base remote> <base rest> <known remote>...
# NEW-7 to NEW-10, NEW-25 to NEW-39: a bare name that isn't a local branch. The base_* are
# as _gitwt_new_base sets them; <known remote>s are those that had <branch> before any fetch.
_gitwt_new_bare() {
  local branch="$1" fetch="$2" fetched="$3" cur="$4" from="$5" base_kind="$6" base_ref="$7"
  local base_name="$8" base_remote="$9" base_rest="${10}" q r
  shift 10
  local -a known
  known=("$@")
  q="$(_gitwt_shq "$branch")"
  if (( fetch )); then
    known=()
    while IFS= read -r r; do [[ -n "$r" ]] && known+=("$r"); done < <(_gitwt_remotes_having "$branch")
  fi

  if (( ${#known[@]} > 0 )); then
    if [[ -n "$from" ]]; then
      _gitwt_new_explain_exists "$branch" "${known[@]:0:1}" "$fetch"
      return 1
    fi
    local pick=""
    if (( ${#known[@]} == 1 )); then
      pick="${known[@]:0:1}"
    else
      local default
      default="$(git config --get checkout.defaultRemote 2>/dev/null)"
      for r in "${known[@]}"; do [[ "$r" == "$default" ]] && pick="$r"; done
      if [[ -z "$pick" ]]; then
        echo "Error: '$branch' is on several remotes: ${known[*]}. Pick one:" >&2
        for r in "${known[@]}"; do echo "  gitwt new $r/$q" >&2; done
        return 1
      fi
    fi
    local stale=1
    [[ "$fetched" == *" $pick "* ]] && stale=0
    _gitwt_new_track "$branch" "$pick/$branch" "$stale"
    return
  fi

  # A new branch
  if [[ -n "$from" ]]; then
    if [[ "$base_kind" == remote ]] && ! git show-ref --verify --quiet "$base_ref"; then
      echo "Error: '$base_remote' has no branch '$base_rest'." >&2
      return 1
    fi
    if (( fetch )) && [[ "$base_kind" == local ]]; then
      _gitwt_new_fetched_base "${base_ref#refs/heads/}" "$branch" || return 1
    fi
    _gitwt_new_branch "$branch" "$base_ref" "$base_name"
    return
  fi
  if [[ -z "$cur" ]]; then
    echo "Error: no current branch to start from (you're on a detached HEAD)." >&2
    echo "To start from a branch or commit: gitwt new $q --from <branch or commit>" >&2
    return 1
  fi
  base_ref="refs/heads/$cur" base_name="$cur"
  if (( fetch )); then
    _gitwt_new_fetched_base "$cur" "$branch" || return 1
  fi
  _gitwt_new_branch "$branch" "$base_ref" "$base_name"
}

# The start of a new branch with --fetch (NEW-33 to NEW-35): sets the caller's base_ref and
# base_name to local branch <base> or its upstream, whichever contains the other.
_gitwt_new_fetched_base() {
  local bb="$1" branch="$2" up_ref up_remote u ahead behind
  if ! _gitwt_remote_upstream "$bb"; then
    echo "Note: '$bb' has no remote upstream; starting from your local '$bb'." >&2
    return 0
  fi
  u="${up_ref#refs/remotes/}"
  if ! git show-ref --verify --quiet "$up_ref"; then
    echo "Note: '$u' no longer exists; starting from your local '$bb'." >&2
    return 0
  fi
  _gitwt_ahead_behind "refs/heads/$bb" "$up_ref"
  if (( ahead > 0 && behind > 0 )); then
    echo "Error: '$bb' and '$u' have diverged ($ahead and $behind commits)." >&2
    echo "To start from '$u': gitwt new $(_gitwt_shq "$branch") --from $(_gitwt_shq "$u")" >&2
    echo "To start from your '$bb': gitwt new $(_gitwt_shq "$branch") --from $(_gitwt_shq "$bb")" >&2
    return 1
  fi
  if (( behind > 0 )); then
    echo "'$bb' is $behind commit(s) behind '$u'; starting from '$u'."
    base_ref="$up_ref" base_name="$u"
  else
    echo "Starting from '$bb', which has everything in '$u'."
  fi
}

# NEW-10, NEW-39: --from with a branch a remote already has.
_gitwt_new_explain_exists() {
  local branch="$1" remote="$2" fetched="$3"
  echo "Error: '$branch' already exists on '$remote', and --from is only for new branches." >&2
  echo "To work on it: gitwt new $(_gitwt_shq "$branch"). For a new branch, pick another name." >&2
  (( fetched )) || echo "If it was deleted there, add --fetch to refresh." >&2
}

# NEW-45: --fetch with a bare name, and no remote to fetch.
_gitwt_new_explain_no_fetch_remote() {
  local branch="$1" q r any=0
  q="$(_gitwt_shq "$branch")"
  echo "Error: no remote to fetch: set checkout.defaultRemote, or name the remote." >&2
  while IFS= read -r r; do
    [[ -n "$r" ]] || continue
    any=1
    echo "  gitwt new $r/$q --fetch" >&2
  done < <(git remote 2>/dev/null)
  (( any )) || echo "This repo has no remotes." >&2
  echo "Or without fetching: gitwt new $q" >&2
}

# -----------------------------------------------------------------------------
# MARK: - gitwt new: adding the worktree
# -----------------------------------------------------------------------------

# Brings existing local <branch> to <remote-ref> (named <remote-name>) when that's safe, then
# makes sure it has a worktree: NEW-14 to NEW-17b, and NEW-4. <set-upstream> is 1 to make
# <branch> track <remote-ref> afterwards (NEW-19).
_gitwt_new_match_remote() {
  local branch="$1" rref="$2" rname="$3" set_upstream="$4"
  local record ahead behind q
  q="$(_gitwt_shq "$branch")"
  record="$(_gitwt_record_of_branch "$branch")"
  _gitwt_ahead_behind "refs/heads/$branch" "$rref"

  if (( ahead > 0 && behind > 0 )); then
    echo "Error: '$branch' and '$rname' have diverged ($ahead and $behind commits)." >&2
    echo "For your local '$branch': gitwt new $q" >&2
    echo "For '$rname' on a new branch: gitwt new <name> --from $(_gitwt_shq "$rname")" >&2
    return 1
  fi
  if (( behind > 0 )) && [[ -n "$record" && -d "$record" ]]; then
    echo "Error: '$branch' is checked out at $record, $behind commit(s) behind '$rname'." >&2
    echo "To update it there: git -C $(_gitwt_shq "$record") merge --ff-only $(_gitwt_shq "$rname")" >&2
    return 1
  fi

  local note=""
  (( ahead > 0 )) && note="Note: '$branch' is $ahead commit(s) ahead of '$rname'; using your local '$branch'."
  if [[ -n "$record" && -d "$record" ]]; then
    [[ -n "$note" ]] && echo "$note"
    if (( set_upstream )); then
      _gitwt_set_upstream "$branch" "$rname" && echo "'$branch' now tracks '$rname'."
    fi
    _gitwt_new_switch "$branch" "$record"
    return
  fi
  local target="" upstream=""
  if (( behind > 0 )); then
    target="$(git rev-parse "$rref")"
    note="Fast-forwarded '$branch' by $behind commit(s) to '$rname'."
  fi
  (( set_upstream )) && upstream="$rname"
  _gitwt_new_existing "$branch" "$target" "$note" "$upstream" "$record"
}

# Adds a worktree for existing local <branch>, first moving it to <target-commit> when given
# (a fast-forward the caller has checked). If adding fails, the branch is put back. Once it's
# added, prints <note> and sets <upstream> as the branch's upstream, when given. With
# <stale record>, drops that record first (NEW-2), but only once the new folder is known to
# be free, so a refused new leaves it as it was.
_gitwt_new_existing() {
  local branch="$1" target="$2" note="${3:-}" upstream="${4:-}" stale="${5:-}" wt_dir old
  if [[ -n "$stale" ]] && _gitwt_is_locked "$stale"; then
    _gitwt_explain_locked "'$branch' has a worktree record whose folder is gone, but it's locked" "$stale"
    return 1
  fi
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
  if [[ -n "$stale" ]]; then
    git worktree remove "$stale" || return 1
    echo "'$branch' had a worktree whose folder is gone; dropped that record: $stale"
  fi
  old="$(git rev-parse "refs/heads/$branch")"
  if [[ -n "$target" ]]; then
    git update-ref "refs/heads/$branch" "$target" "$old" || return 1
  fi
  echo "Creating a worktree for '$branch' at: $wt_dir"
  if ! git worktree add "$wt_dir" "$branch"; then
    [[ -n "$target" ]] && git update-ref "refs/heads/$branch" "$old" "$target"
    return 1
  fi
  [[ -n "$note" ]] && echo "$note"
  if [[ -n "$upstream" ]]; then
    _gitwt_set_upstream "$branch" "$upstream" && echo "'$branch' now tracks '$upstream'."
  fi
  _gitwt_finish_new "$wt_dir" "$branch"
}

# Creates local <branch> tracking <remote-ref> (named <remote-name>) in a new worktree
# (NEW-7, NEW-11). <stale> is 1 when that remote wasn't fetched in this run.
_gitwt_new_track() {
  local branch="$1" rname="$2" stale="$3" wt_dir when=""
  (( stale )) && when=" (as of your last fetch)"
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
  echo "Creating '$branch' tracking '$rname'$when at: $wt_dir"
  _gitwt_add_new_branch "$branch" "$wt_dir" "$rname" || return 1
  _gitwt_set_upstream "$branch" "$rname"
  _gitwt_finish_new "$wt_dir" "$branch"
}

# Creates new <branch> from <base-ref> (shown as <base-name>), with no upstream (NEW-25).
_gitwt_new_branch() {
  local branch="$1" base="$2" base_name="$3" wt_dir
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
  echo "Creating new branch '$branch' from '$base_name' at: $wt_dir"
  _gitwt_add_new_branch "$branch" "$wt_dir" "$base" || return 1
  _gitwt_finish_new "$wt_dir" "$branch"
}

# Adds a worktree at <dir> on a new <branch> starting at <start>. git creates the branch before
# the folder, so if adding fails, the branch it left is deleted: a refused new changes nothing.
_gitwt_add_new_branch() {
  local existed=0
  git show-ref --verify --quiet "refs/heads/$1" && existed=1
  git worktree add --no-track -b "$1" "$2" "$3" && return 0
  (( existed )) || git branch -q -D "$1" >/dev/null 2>&1
  return 1
}

# Prints where <branch>'s worktree goes, failing (with why) when that folder is taken.
_gitwt_new_path() {
  local wt_dir
  wt_dir="$(_gitwt_generate_path "$1")" || return 1
  if [[ -e "$wt_dir" || -L "$wt_dir" ]]; then
    _gitwt_explain_existing_path "$1" "$wt_dir"
    return 1
  fi
  printf '%s\n' "$wt_dir"
}

# Switches to the live worktree of local <branch> (NEW-1).
_gitwt_new_switch() {
  echo "'$1' already has a worktree — switching to it: $2"
  cd "$2" || return 1
}

# -----------------------------------------------------------------------------
# MARK: - setting up new worktrees
# -----------------------------------------------------------------------------

# Sets up a worktree that was just added, then cd's into it. Runs from the caller's directory.
_gitwt_finish_new() {
  local worktree="$1" branch="$2" main_root setup_status=0
  main_root="$(_gitwt_main_repo_root)"

  _gitwt_note_if_untracked_in_repo "$worktree"
  _gitwt_copy_included "$main_root" "$worktree" || setup_status=1
  _gitwt_run_post_create "$worktree" "$branch" "$main_root" || setup_status=1

  echo "Done! Switching into it now..."
  cd "$worktree" || return 1
  return $setup_status
}

# Prints the files in <dir> that a .worktreeinclude lists and git ignores, NUL-separated.
# The list is <dir>/.worktreeinclude, or <include-file> when given.
_gitwt_included_files() {
  local dir="$1" include="${2:-$1/.worktreeinclude}"
  [[ -f "$include" ]] || return 0
  git -C "$dir" ls-files -z --others --ignored --exclude-from="$include" 2>/dev/null \
    | git -C "$dir" check-ignore -z --stdin 2>/dev/null
  return 0
}

# Copies the included files from <source> to <dest>. Anything already at <dest> is left alone.
# Returns non-zero if any file could not be copied.
_gitwt_copy_included() {
  local source_dir="$1" dest_dir="$2" file copied=0 skipped=0 failed=0

  while IFS= read -r -d '' file; do
    if [[ -e "$dest_dir/$file" || -L "$dest_dir/$file" ]]; then
      skipped=$((skipped + 1))
    elif mkdir -p "$(dirname "$dest_dir/$file")" && cp -Pp "$source_dir/$file" "$dest_dir/$file"; then
      copied=$((copied + 1))
    else
      echo "Warning: could not copy '$file'." >&2
      failed=$((failed + 1))
    fi
  done < <(_gitwt_included_files "$source_dir")

  (( copied > 0 ))  && echo "Copied $copied file(s) listed in .worktreeinclude."
  (( skipped > 0 )) && echo "Skipped $skipped listed file(s) already there."
  if (( failed > 0 )); then
    echo "Error: worktree added, but $failed file(s) listed in .worktreeinclude weren't copied." >&2
    return 1
  fi
  return 0
}

# Runs the setup script inside <worktree>. The script is the file named by `gitwt.postCreate`
# (a path relative to the worktree root) or, when that isn't set, .gitwt/post-create. Setting it
# to an empty value turns setup off. The script comes from the repo, so it only runs once this
# exact version is approved; the approval is stored as its hash in the repo's local git config.
# Returns non-zero if the script failed, or if the configured script can't be used.
_gitwt_run_post_create() {
  local worktree="$1" branch="$2" main_root="$3"
  local rel configured=0

  if rel="$(git -C "$worktree" config --get gitwt.postCreate)"; then
    configured=1
    [[ -n "$rel" ]] || return 0
  else
    rel=".gitwt/post-create"
  fi

  local script="$worktree/$rel"

  if (( configured )); then
    case "/$rel/" in
      //*|*/../*)
        echo "Warning: gitwt.postCreate must be a path inside the repo, not '$rel'. No setup script was run." >&2
        return 1 ;;
    esac
    if [[ ! -f "$script" ]]; then
      echo "Warning: gitwt.postCreate is set to '$rel', but that file doesn't exist in the new worktree. No setup script was run." >&2
      return 1
    fi
    if [[ ! -x "$script" ]]; then
      echo "Warning: gitwt.postCreate is set to '$rel', but that file isn't executable. No setup script was run." >&2
      return 1
    fi
  else
    [[ -f "$script" ]] || return 0
    if [[ ! -x "$script" ]]; then
      echo "Note: $rel is not executable, skipping it." >&2
      return 0
    fi
  fi

  local script_hash answer
  script_hash="$(git -C "$worktree" hash-object --no-filters "$script")"
  if [[ "$(git -C "$worktree" config --get gitwt.postCreateApproved)" != "$script_hash" ]]; then
    if [[ ! -t 0 ]]; then
      echo "Note: $rel is not approved, so it was skipped." >&2
      echo "To approve this version: git config gitwt.postCreateApproved $script_hash" >&2
      echo "To run it by hand: (cd $(_gitwt_shq "$worktree") && $(_gitwt_shq "./$rel"))" >&2
      return 0
    fi
    printf "This repo has a setup script that hasn't been approved: %s\n" "$script"
    printf "Review it first if you're unsure. Run it now and whenever it's unchanged? [y/N] "
    read -r answer
    case "$answer" in
      y|Y|yes) git -C "$worktree" config --local gitwt.postCreateApproved "$script_hash" ;;
      *)       echo "Skipped $rel."; return 0 ;;
    esac
  fi

  echo "Running $rel..."
  if ! ( cd "$worktree" && GITWT_BRANCH="$branch" GITWT_WORKTREE="$worktree" GITWT_MAIN_ROOT="$main_root" "$script" ); then
    echo "Warning: $rel failed. The worktree was still created." >&2
    return 1
  fi
}

# -----------------------------------------------------------------------------
# MARK: - gitwt switch
# -----------------------------------------------------------------------------

_gitwt_switch() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args switch 1 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  if [[ -z "${1:-}" ]]; then
    _gitwt_usage_error switch "gitwt switch needs a branch or a worktree's path."
    return 1
  fi
  _gitwt_require_repo || return 1

  local t_path t_branch t_kind t_locked t_main t_root t_nested=""
  _gitwt_resolve_target switch "$1" || return 1

  if [[ "$PWD" -ef "$t_path" ]]; then
    echo "Already at $t_path"
    return 0
  fi
  echo "Switching to worktree: $t_path"
  cd "$t_path" || return 1
}

# -----------------------------------------------------------------------------
# MARK: - gitwt remove
# -----------------------------------------------------------------------------

_gitwt_remove() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args remove 1 --branch --force -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  local target="${1:-}" delete_branch="${opts[branch]:-0}" force="${opts[force]:-0}"

  if [[ -z "$target" ]]; then
    _gitwt_usage_error remove "gitwt remove needs a branch or a worktree's path."
    return 1
  fi
  _gitwt_require_repo || return 1

  local main_root q lost=0 lost_vs="" t_path t_branch t_kind t_locked t_main t_root t_nested=""
  q="$(_gitwt_shq "$target")"
  _gitwt_remove_target "$target" "$delete_branch" || return 1
  if [[ -n "$t_nested" ]]; then
    _gitwt_explain_nested remove "$t_nested"
    return 1
  fi

  # Checked before anything is removed (RM-10)
  if (( delete_branch )); then
    _gitwt_count_lost "$t_branch" "$main_root"
    if (( lost != 0 && ! force )); then
      _gitwt_explain_lost "$t_branch" "$lost" "$lost_vs" "$q"
      return 1
    fi
  fi
  if [[ "$t_kind" == none ]]; then
    _gitwt_delete_branch "$t_branch" "$lost" "$lost_vs" 0
    return
  fi

  # RM-12: a stale worktree's folder is already gone; drop just its record
  if [[ "$t_kind" == stale ]]; then
    git worktree remove "$t_path" || return 1
    echo "Removed the record of a worktree whose folder was gone: $t_path"
    (( delete_branch )) && { _gitwt_delete_branch "$t_branch" "$lost" "$lost_vs" 1 || return 1; }
    return 0
  fi

  (( force )) || _gitwt_remove_check_files "$t_path" "$main_root" "$target" || return 1

  # Leave the worktree only now that removal goes ahead
  local prev_dir="$PWD" inside=0 inside_rest
  if _gitwt_in_dir "$(_gitwt_physical "$t_path")"; then
    inside=1
    echo "Currently inside worktree — returning to main repo: $main_root"
    cd "$main_root" || return 1
  fi

  echo "Removing worktree: $t_path"
  local -a force_flag
  force_flag=()
  (( force )) && force_flag=(--force)
  if ! git worktree remove "${force_flag[@]}" "$t_path"; then
    # git explains why above; go back to where you were
    (( inside )) && [[ -d "$prev_dir" ]] && cd "$prev_dir"
    return 1
  fi
  echo "Worktree removed."

  if (( delete_branch )); then
    _gitwt_delete_branch "$t_branch" "$lost" "$lost_vs" 1 || return 1
  fi
  return 0
}

# _gitwt_remove_target <target> <delete branch: 0 or 1>
# Sets the caller's t_* (as _gitwt_resolve_target does) and `main_root` for the worktree
# `remove` acts on, failing on the main repo, a detached worktree with --branch, or a
# locked one. With --branch, a local branch with no worktree gives t_kind=none (RM-16).
_gitwt_remove_target() {
  local target="$1" delete_branch="$2"
  if (( delete_branch )) && ! _gitwt_is_path "$target" \
      && git show-ref --verify --quiet "refs/heads/$target" \
      && [[ -z "$(_gitwt_record_of_branch "$target")" ]]; then
    t_branch="$target" t_kind=none
    main_root="$(_gitwt_main_repo_root)"
    return 0
  fi
  _gitwt_resolve_target remove "$target" || return 1
  main_root="$t_root"
  if (( t_main )); then
    echo "Error: that's the main repo, which can't be removed." >&2
    return 1
  fi
  if (( delete_branch )) && [[ -z "$t_branch" ]]; then
    echo "Error: that worktree has a detached HEAD, so there's no branch to delete." >&2
    echo "To remove the worktree: gitwt remove $(_gitwt_shq "$t_path")" >&2
    return 1
  fi
  if [[ -n "$t_locked" ]]; then
    _gitwt_explain_locked "that worktree is locked, so gitwt won't remove it" "$t_path"
    return 1
  fi
}

# _gitwt_remove_check_files <worktree path> <main root> <target>
# Fails, saying what to do, when removing the worktree would lose files: uncommitted
# changes, untracked files, initialised submodules, or changed or worktree-only files listed
# in .worktreeinclude (RM-2 to RM-4). Otherwise notes the unlisted ignored files that go with
# it (RM-1). <target> is how the user named it, for the commands it suggests.
_gitwt_remove_check_files() {
  local t_path="$1" main_root="$2" target="$3" q
  q="$(_gitwt_shq "$target")"
  if [[ -n "$(git -C "$t_path" status --porcelain 2>/dev/null)" ]]; then
    echo "Error: that worktree has uncommitted changes or untracked files. Commit or stash them first." >&2
    echo "To remove it anyway: gitwt remove $q --force (this permanently discards them)." >&2
    return 1
  fi
  if [[ -n "$(git -C "$t_path" submodule status 2>/dev/null | grep -v '^-')" ]]; then
    echo "Error: that worktree has initialised submodules, which would be deleted with it." >&2
    echo "To remove it anyway: gitwt remove $q --force" >&2
    return 1
  fi
  _gitwt_check_listed_files "$t_path" "$main_root" "$target" || return 1
  _gitwt_note_unlisted_ignored "$t_path" "$main_root"
}

# For `remove --branch`: sets the caller's `lost` to the number of <branch>'s commits that
# aren't in its upstream, or, with no upstream or a gone one, in the main repo's current branch
# (its HEAD commit when detached), and `lost_vs` to the name of what it was compared with.
# When that can't be counted (the main repo's branch has no commits yet), sets `lost` to -1 and
# returns 1, so the caller refuses rather than assume nothing would be lost.
_gitwt_count_lost() {
  local branch="$1" main_root="$2" up_ref up_remote compare
  if _gitwt_remote_upstream "$branch" && git show-ref --verify --quiet "$up_ref"; then
    compare="$up_ref" lost_vs="${up_ref#refs/remotes/}"
  elif compare="$(git -C "$main_root" symbolic-ref -q HEAD 2>/dev/null)"; then
    lost_vs="${compare#refs/heads/}"
  else
    compare="$(git -C "$main_root" rev-parse -q --verify HEAD 2>/dev/null)"
    lost_vs="the main repo's HEAD (${compare:0:7})"
  fi
  if [[ -n "$compare" ]] && lost="$(git rev-list --count "$compare..refs/heads/$branch" 2>/dev/null)"; then
    return 0
  fi
  lost=-1
  return 1
}

# Deletes local <branch> after its worktree is gone (or when it had none). <lost> and <lost_vs>
# come from _gitwt_count_lost; the caller has already refused if commits would be lost without
# --force. Returns 1 if git couldn't delete it.
_gitwt_delete_branch() {
  local branch="$1" lost="$2" lost_vs="$3" had_worktree="$4" sha out
  sha="$(git rev-parse --short "refs/heads/$branch")"
  if ! out="$(git branch -D "$branch" 2>&1)"; then
    if (( had_worktree )); then
      echo "Error: worktree removed, but '$branch' was kept: ${out#error: }" >&2
    else
      echo "Error: couldn't delete '$branch': ${out#error: }" >&2
    fi
    return 1
  fi
  if (( lost > 0 )); then
    echo "Branch '$branch' deleted, with $lost commit(s) not in '$lost_vs'."
    echo "To get it back: git branch $(_gitwt_shq "$branch") $sha"
  elif (( lost < 0 )); then
    echo "Branch '$branch' deleted, without checking its commits against '$lost_vs'."
    echo "To get it back: git branch $(_gitwt_shq "$branch") $sha"
  else
    echo "Branch '$branch' deleted."
  fi
}

# Explains RM-10: deleting <branch> would lose <lost> commits not in <lost_vs>. A <lost> of -1
# means they couldn't be counted, so gitwt can't tell.
_gitwt_explain_lost() {
  local branch="$1" lost="$2" lost_vs="$3" q="$4"
  if (( lost < 0 )); then
    echo "Error: can't tell whether deleting '$branch' would lose commits: '$lost_vs' has no commits yet to compare with." >&2
  else
    echo "Error: '$branch' has $lost commit(s) not in '$lost_vs', which deleting it would lose." >&2
  fi
  echo "To delete it anyway: gitwt remove $q --branch --force" >&2
  echo "To keep the branch: gitwt remove $q" >&2
}

# _gitwt_explain_nested <command> <nested path>
# Explains RM-17 and MV-15: another worktree is inside the one being removed or moved, and
# would be deleted or left behind as a stale record. --force doesn't override it.
_gitwt_explain_nested() {
  local q
  q="$(_gitwt_shq "$2")"
  if [[ "$1" == remove ]]; then
    echo "Error: another worktree is inside this one, and would be deleted with it: $2" >&2
  else
    echo "Error: another worktree is inside this one, and git would lose track of it: $2" >&2
  fi
  echo "Move it out first: gitwt move $q <new path>" >&2
  echo "Or remove it: gitwt remove $q" >&2
}

# Fails with <why>, naming the unlock command for the worktree at <path> (RM-6, RM-13).
_gitwt_explain_locked() {
  echo "Error: $1: $2" >&2
  echo "If the lock is no longer needed: git worktree unlock $(_gitwt_shq "$2")" >&2
}

# Refuses (returns 1) when removing <worktree> would lose a file listed in the main repo's
# .worktreeinclude: one changed in the worktree, or one that exists only there. An unchanged
# copy is fine, because the main repo still has it. Never prompts and never writes anywhere.
_gitwt_check_listed_files() {
  local worktree="$1" main_root="$2" branch="$3"
  local file
  local -a changed only
  changed=(); only=()

  while IFS= read -r -d '' file; do
    if [[ -e "$main_root/$file" || -L "$main_root/$file" ]]; then
      _gitwt_same_file "$main_root/$file" "$worktree/$file" || changed+=("$file")
    else
      only+=("$file")
    fi
  done < <(_gitwt_included_files "$worktree" "$main_root/.worktreeinclude")

  (( ${#changed[@]} + ${#only[@]} > 0 )) || return 0

  echo "Error: removing this worktree would lose files listed in .worktreeinclude." >&2
  if (( ${#changed[@]} > 0 )); then
    echo "Changed here, so they differ from the main repo's copy. To compare:" >&2
    for file in "${changed[@]}"; do
      echo "  diff $(_gitwt_quote "$main_root/$file") $(_gitwt_quote "$worktree/$file")" >&2
    done
  fi
  if (( ${#only[@]} > 0 )); then
    echo "Only in this worktree. To keep a copy in the main repo:" >&2
    local dest dest_dir
    for file in "${only[@]}"; do
      dest="$main_root/$file"
      dest_dir="$(dirname "$dest")"
      if [[ -d "$dest_dir" ]]; then
        echo "  cp -p $(_gitwt_quote "$worktree/$file") $(_gitwt_quote "$dest")" >&2
      else
        echo "  mkdir -p $(_gitwt_quote "$dest_dir") && cp -p $(_gitwt_quote "$worktree/$file") $(_gitwt_quote "$dest")" >&2
      fi
      if ! git -C "$main_root" check-ignore -q -- "$file" 2>/dev/null; then
        echo "    Careful: '$file' isn't ignored in the main repo, so a copy there could be committed." >&2
      fi
    done
  fi
  echo "To remove it anyway and lose them: gitwt remove $(_gitwt_shq "$branch") --force" >&2
  return 1
}

# Mentions, in one line, the ignored files removal will delete that .worktreeinclude doesn't list,
# such as node_modules/. They never block removal.
_gitwt_note_unlisted_ignored() {
  local worktree="$1" main_root="$2"
  local entry listed=$'\n' count=0 shown=""

  while IFS= read -r -d '' entry; do
    listed+="$entry"$'\n'
  done < <(_gitwt_included_files "$worktree" "$main_root/.worktreeinclude")

  # --directory collapses an ignored folder such as node_modules/ into one entry
  while IFS= read -r -d '' entry; do
    [[ "$listed" == *$'\n'"$entry"$'\n'* ]] && continue
    count=$((count + 1))
    (( count <= 3 )) && shown="${shown:+$shown, }$entry"
  done < <(git -C "$worktree" ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null)

  (( count > 0 )) || return 0
  (( count > 3 )) && shown="$shown, and $((count - 3)) more"
  echo "Note: also deleting ignored files: $shown" >&2
  if [[ ! -f "$main_root/.worktreeinclude" ]]; then
    echo "Tip: to have gitwt check files such as .env before removing, list them in .worktreeinclude." >&2
  fi
  return 0
}

# -----------------------------------------------------------------------------
# MARK: - gitwt move
# -----------------------------------------------------------------------------

_gitwt_move() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args move 2 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  local target="${1:-}" dest="${2:-}"

  if [[ -z "$target" ]]; then
    _gitwt_usage_error move "gitwt move needs a branch or a worktree's path."
    return 1
  fi
  _gitwt_require_repo || return 1

  local t_path t_branch t_kind t_locked t_main t_root t_nested=""
  _gitwt_resolve_target move "$target" || return 1
  if (( t_main )); then
    echo "Error: that's the main repo, which can't be moved." >&2
    return 1
  fi
  if [[ -z "$t_branch" && -z "$dest" ]]; then
    echo "Error: that worktree has a detached HEAD, so there's no branch for gitwt.path to place." >&2
    echo "To move it: gitwt move $(_gitwt_shq "$t_path") <new path>" >&2
    return 1
  fi
  # Messages name the branch, or the folder of a detached worktree
  local label="${t_branch:-$t_path}" worktree_path="$t_path" main_root="$t_root" wt_physical
  wt_physical="$(_gitwt_physical "$worktree_path")"
  if [[ -z "$wt_physical" ]]; then
    echo "Error: could not open the worktree at: $worktree_path" >&2
    return 1
  fi

  local auto=0 rc=0
  _gitwt_move_destination "$dest" "$t_branch" "$label" "$worktree_path" "$wt_physical" || rc=$?
  (( rc == 2 )) && return 0
  (( rc == 0 )) || return 1
  if [[ -n "$t_nested" ]]; then
    _gitwt_explain_nested move "$t_nested"
    return 1
  fi
  _gitwt_move_check "$dest" "$auto" "$t_branch" "$t_locked" "$label" "$worktree_path" "$wt_physical" || return 1

  local made_top inside_rest inside=0
  _gitwt_make_parents "$(dirname "$dest")" || return 1
  _gitwt_in_dir "$wt_physical" && inside=1

  echo "Moving '$label' to: $dest"
  if ! git -C "$main_root" worktree move "$worktree_path" "$dest"; then
    [[ -n "$made_top" ]] && _gitwt_remove_created_dirs "$(dirname "$dest")" "$made_top"
    if [[ -f "$worktree_path/.gitmodules" ]]; then
      echo "Tip: git can't move a worktree that contains submodules. Push or commit your work, remove it, then create it again there with: $(_gitwt_move_recreate_command "$dest" "$t_branch" "$worktree_path")" >&2
    fi
    return 1
  fi

  if (( inside )); then
    cd "$dest$inside_rest" 2>/dev/null || cd "$dest" || return 1
    echo "You were inside it, so you're now at: $PWD"
  fi
  _gitwt_note_if_untracked_in_repo "$dest"
  echo "Done. Files are unchanged. Anything that saved the old full path may need recreating or"
  echo "restarting: virtualenvs, build caches, absolute symlinks, or programs still running there."
}

# _gitwt_move_destination <path> <branch> <label> <worktree path> <physical worktree path>
# Sets the caller's `dest` to where the worktree goes: <path> (into it, if it's an existing
# folder or ends in /), or, when <path> is empty, where gitwt.path puts <branch> (setting the
# caller's `auto` to 1). Returns 2 after saying so when it's already there, 1 on an error.
_gitwt_move_destination() {
  local t_branch="$2" label="$3" worktree_path="$4" wt_physical="$5"
  dest="$1"
  if [[ -z "$dest" ]]; then
    auto=1
    dest="$(_gitwt_generate_path "$t_branch")" || return 1
  else
    # ~ as a shell would expand it, for a path that was quoted: '~/x'
    dest="$(_gitwt_expand_tilde "$dest")"
    [[ "$dest" == /* ]] || dest="$PWD/$dest"
    # The worktree's own folder, however it's written, means it's already there
    if [[ -d "$dest" && "$(_gitwt_physical "$dest")" == "$wt_physical" ]]; then
      echo "'$label' is already at: $worktree_path"
      return 2
    fi
    # An existing folder, or a path ending in /, means "into this folder". A symlink to a
    # folder is not followed: it's treated as the destination itself, which already exists.
    if [[ "$dest" == */ || ( -d "$dest" && ! -L "$dest" ) ]]; then
      dest="${dest%/}/$(basename "$worktree_path")"
    fi
    dest="$(_gitwt_normalize_path "$dest")"
  fi
  if [[ "$dest" == "$worktree_path" || ( -d "$dest" && "$(_gitwt_physical "$dest")" == "$wt_physical" ) ]]; then
    echo "'$label' is already at: $worktree_path"
    return 2
  fi
  return 0
}

# _gitwt_move_check <dest> <auto> <branch> <locked> <label> <worktree path> <physical path>
# Fails, saying why, when the worktree can't go to <dest>: it's taken, it's under a file,
# it's inside the worktree itself, the worktree is <locked>, or it's on another drive.
# <auto> is 1 when <dest> came from gitwt.path.
_gitwt_move_check() {
  local dest="$1" auto="$2" t_branch="$3" t_locked="$4" label="$5" worktree_path="$6" wt_physical="$7"
  if [[ -e "$dest" || -L "$dest" ]]; then
    if (( auto )); then
      _gitwt_explain_existing_path "$t_branch" "$dest"
    else
      echo "Error: destination already exists: $dest" >&2
    fi
    return 1
  fi

  # Resolve the nearest existing folder, so a symlink into the worktree is caught too
  local ancestor ancestor_physical
  ancestor="$(_gitwt_existing_ancestor "$(dirname "$dest")")"
  if [[ ! -d "$ancestor" ]]; then
    echo "Error: $ancestor is a file, so it can't hold the destination: $dest" >&2
    return 1
  fi
  ancestor_physical="$(_gitwt_physical "$ancestor")"
  if [[ "$dest" == "$worktree_path/"* || "$dest" == "$wt_physical/"* \
        || "$ancestor_physical" == "$wt_physical" || "$ancestor_physical" == "$wt_physical/"* ]]; then
    echo "Error: can't move a worktree into itself: $dest" >&2
    return 1
  fi

  if [[ -n "$t_locked" ]]; then
    echo "Error: '$label' is locked, so git won't move it." >&2
    echo "If the lock is no longer needed: git worktree unlock $(_gitwt_shq "$worktree_path")" >&2
    echo "Then move it again." >&2
    return 1
  fi

  if [[ "$(_gitwt_mount_of "$worktree_path")" != "$(_gitwt_mount_of "$dest")" ]]; then
    echo "Error: $dest is on a different drive, and git can only move a worktree within one drive." >&2
    echo "Tip: push or commit your work, remove this worktree, then create it again there with: $(_gitwt_move_recreate_command "$dest" "$t_branch" "$worktree_path")" >&2
    return 1
  fi
}

# _gitwt_move_recreate_command <dest> <branch> <worktree path>
# Prints the command that recreates the worktree at <dest> when git can't move it: from its
# <branch>, or the commit of a detached one.
_gitwt_move_recreate_command() {
  echo "git worktree add $(_gitwt_quote "$1") ${2:-$(git -C "$3" rev-parse --short HEAD)}"
}

# -----------------------------------------------------------------------------
# MARK: - gitwt list
# -----------------------------------------------------------------------------

_gitwt_list() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args list 0 '-l|--long' '-s|--short' -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  if [[ -n "${opts[long]:-}" && -n "${opts[short]:-}" ]]; then
    _gitwt_usage_error list "-l and -s can't be used together; pick one."
    return 1
  fi
  # No _gitwt_require_repo: reading the worktrees says so itself, without another git command
  local mode=default
  [[ -n "${opts[short]:-}" ]] && mode=short
  [[ -n "${opts[long]:-}" ]] && mode=long
  case "$mode" in
    short) _gitwt_list_short ;;
    long)  _gitwt_list_table 1 ;;
    *)     _gitwt_list_table 0 ;;
  esac
}

# `gitwt ls -s`: branch and full path only, from a single `git worktree list` and no other
# git commands, with no header, for scripts. Paths are never written with ~ (LS-3).
_gitwt_list_short() {
  local main_root="" entry current mark
  local f_label f_path f_kind f_head f_locked f_branch
  local -a rows stale_paths table
  rows=(); stale_paths=(); table=()
  _gitwt_read_worktrees
  if [[ -z "$main_root" ]]; then
    echo "Error: not inside a git repo." >&2
    return 1
  fi

  _gitwt_current_worktree "${rows[@]}"
  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == stale ]] && stale_paths+=("${f_branch:-$f_path}")
    mark=" "
    [[ "$f_path" == "$current" ]] && mark="*"
    table+=("$mark" "$f_label" "$f_path")
  done
  _gitwt_table -1 3 "${table[@]}"

  if (( ${#stale_paths[@]} > 0 )); then _gitwt_stale_tip "${stale_paths[@]}"; fi
}

# `gitwt ls` and `gitwt ls -l`. The default reads git's records only: one `git worktree list`,
# one `git for-each-ref` for every branch's ahead/behind, and one `git log` for every
# worktree's last commit, so it stays instant however many worktrees there are. `-l` adds
# CHANGES, which needs a `git status` in each worktree and reads every file.
_gitwt_list_table() {
  local long="$1" main_root="" entry current shown mark locked sync age changes n=0
  local f_label f_path f_kind f_head f_locked f_branch
  local -a rows stale_paths table homes
  local -A upstreams ages counts
  rows=(); stale_paths=(); homes=("$HOME")
  _gitwt_read_worktrees
  if [[ -z "$main_root" ]]; then
    echo "Error: not inside a git repo." >&2
    return 1
  fi

  # git records physical paths, so a symlinked $HOME is matched by its physical path too
  local home_phys
  home_phys="$(_gitwt_physical "$HOME")"
  [[ -n "$home_phys" && "$home_phys" != "${HOME%/}" ]] && homes+=("$home_phys")
  _gitwt_list_read_upstreams "${rows[@]}"
  _gitwt_list_read_ages "${rows[@]}"
  (( long )) && _gitwt_list_read_changes "${rows[@]}"

  # The cells, row by row: the * marker, BRANCH, SYNC, [CHANGES,] LAST COMMIT, PATH, and an
  # unheaded column for (locked)
  if (( long )); then table=("" BRANCH SYNC CHANGES "LAST COMMIT" PATH "")
  else table=("" BRANCH SYNC "LAST COMMIT" PATH "")
  fi
  _gitwt_current_worktree "${rows[@]}"
  for entry in "${rows[@]}"; do
    n=$((n + 1))
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == stale ]] && stale_paths+=("${f_branch:-$f_path}")

    sync="-"
    [[ "$f_kind" == branch ]] && _gitwt_list_sync "${upstreams[$f_label]:-}"
    age="-"
    # A bare repo has no HEAD, and an empty key isn't allowed in bash
    [[ -n "$f_head" ]] && age="${ages[$f_head]:--}"
    _gitwt_home_path "$f_path" "${homes[@]}"
    locked=""
    [[ -n "$f_locked" ]] && locked="(locked)"
    mark=" "
    [[ "$f_path" == "$current" ]] && mark="*"

    if (( long )); then
      _gitwt_list_changes "${counts[$n]:-}"
      table+=("$mark" "$f_label" "$sync" "$changes" "$age" "$shown" "$locked")
    else
      table+=("$mark" "$f_label" "$sync" "$age" "$shown" "$locked")
    fi
  done

  if (( long )); then _gitwt_table -1 --underline - 7 "${table[@]}"
  else _gitwt_table -1 --underline - 6 "${table[@]}"
  fi
  if (( ${#stale_paths[@]} > 0 )); then _gitwt_stale_tip "${stale_paths[@]}"; fi
}

# _gitwt_list_read_upstreams <row>...
# Fills the caller's `upstreams`, keyed by branch, with "<upstream ref><US><track>" for each
# worktree's branch, such as "refs/remotes/origin/x<US>[ahead 1, behind 2]", in one
# command, against the last fetch. Only those branches are asked for, so a repo with many
# other branches stays fast. lstrip=2 gives the plain name even when a tag or remote ref has
# the same name, where refname:short would say heads/<name>.
_gitwt_list_read_upstreams() {
  local entry line us="$_GITWT_US" f_label f_path f_kind f_head f_locked f_branch
  local -a refs
  refs=()
  for entry in "$@"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == branch ]] && refs+=("refs/heads/$f_label")
  done
  (( ${#refs[@]} > 0 )) || return 0
  while IFS= read -r line; do
    upstreams[${line%%"$us"*}]="${line#*"$us"}"
  done < <(git for-each-ref --format="%(refname:lstrip=2)$us%(upstream)$us%(upstream:track)" "${refs[@]}" 2>/dev/null)
}

# _gitwt_list_read_ages <row>...
# Fills the caller's `ages`, keyed by commit, with how long ago each worktree's HEAD was
# committed ("2 hours ago"), in one command.
_gitwt_list_read_ages() {
  local entry line us="$_GITWT_US" f_label f_path f_kind f_head f_locked f_branch
  local -a heads
  heads=()
  for entry in "$@"; do
    _gitwt_row_fields "$entry"
    # An all-zero ID (40 or 64 digits) means a branch with no commits yet
    [[ "$f_head" == *[!0]* ]] && heads+=("$f_head")
  done
  (( ${#heads[@]} > 0 )) || return 0
  while IFS= read -r line; do
    ages[${line%%"$us"*}]="${line#*"$us"}"
  done < <(git log --no-walk --ignore-missing --format="%H$us%cr" "${heads[@]}" 2>/dev/null)
}

# _gitwt_list_read_changes <row>...
# Fills the caller's `counts`, keyed by row number, with "<staged> <modified> <untracked>
# <conflicted>", or "?" when git status failed, for each worktree with files (not stale or
# bare). Runs git status up to 8 at a time.
_gitwt_list_read_changes() {
  local entry line raw n=0 f_label f_path f_kind f_head f_locked f_branch scan=0
  for entry in "$@"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == branch || "$f_kind" == detached ]] && scan=1
  done
  (( scan )) || return 0
  # $(...), not < <(...): in interactive zsh a process substitution doesn't get Ctrl-C, so
  # the git status runs would carry on in the background after you interrupt. The loop
  # uses `if`, not `&&`, so its last command never fails: with pipefail on, a failing loop
  # would fail the whole pipeline.
  raw="$(
    for entry in "$@"; do
      n=$((n + 1))
      _gitwt_row_fields "$entry"
      if [[ "$f_kind" == branch || "$f_kind" == detached ]]; then
        printf '%s\0%s\0' "$f_path" "$n"
      fi
    done | _gitwt_status_counts
  )"
  while IFS= read -r line; do
    [[ -n "$line" ]] && counts[${line%% *}]="${line#* }"
  done <<< "$raw"
}

# Sets the caller's `sync` from a branch's "<upstream ref><US><track>" (see
# _gitwt_list_read_upstreams): "✓ clean", "N ahead", "N behind", both, or "-" with no
# upstream or a gone one.
_gitwt_list_sync() {
  local us="$_GITWT_US" upstream track ahead="" behind=""
  sync="-"
  [[ -n "$1" ]] || return 0
  upstream="${1%%"$us"*}" track="${1#*"$us"}"
  [[ -n "$upstream" && "$track" != "[gone]" ]] || return 0
  if [[ -z "$track" ]]; then
    sync="✓ clean"
    return 0
  fi
  [[ "$track" == *"ahead "* ]] && { ahead="${track#*ahead }"; ahead="${ahead%%[],]*}"; }
  [[ "$track" == *"behind "* ]] && { behind="${track#*behind }"; behind="${behind%%[],]*}"; }
  sync=""
  [[ -n "$ahead" ]] && sync="$ahead ahead"
  [[ -n "$behind" ]] && sync="${sync:+$sync · }$behind behind"
  return 0
}

# Sets the caller's `changes` from a worktree's counts (see _gitwt_list_read_changes):
# "-" when there are none, "?" when git status failed, else as _gitwt_changes_text says.
_gitwt_list_changes() {
  local c_s c_m c_u c_c
  changes="-"
  [[ -n "$1" ]] || return 0
  if [[ "$1" == "?" ]]; then changes="?"; return 0; fi
  read -r c_s c_m c_u c_c <<< "$1"
  _gitwt_changes_text "$c_s" "$c_m" "$c_u" "$c_c"
}

# Runs `git status` in each worktree given as NUL-separated "path, row number" pairs on stdin,
# up to 8 at a time, and prints one line per worktree: "<row> <staged> <modified> <untracked>
# <conflicted>", or "<row> ?" if git status failed (a successful one always starts with a
# "# branch.oid" line). Each line is written in one go, so lines from parallel runs don't mix,
# and no temp files are needed. Counting is done by sh itself, to start fewer programs.
_gitwt_status_counts() {
  xargs -0 -n 2 -P 8 sh -c '
    git -C "$1" status --porcelain=v2 --branch 2>/dev/null | {
      ok=0 s=0 m=0 u=0 c=0
      while IFS= read -r l; do
        case "$l" in
          "# branch.oid "*) ok=1 ;;
          [12]" "*)
            xy=${l#? }; x=${xy%"${xy#?}"}; y=${xy#?}; y=${y%"${y#?}"}
            [ "$x" != . ] && s=$((s + 1))
            case "$y" in M|D) m=$((m + 1)) ;; esac ;;
          "u "*) c=$((c + 1)) ;;
          "? "*) u=$((u + 1)) ;;
        esac
      done
      if [ "$ok" = 1 ]; then echo "$2 $s $m $u $c"; else echo "$2 ?"; fi
    }
  ' sh
}

# Sets the caller's `changes` from "<staged> <modified> <untracked> <conflicted>".
_gitwt_changes_text() {
  local staged="$1" modified="$2" untracked="$3" conflicted="$4"
  changes=""
  (( conflicted > 0 )) && changes="${conflicted} conflicted"
  (( staged     > 0 )) && changes="${changes:+$changes · }${staged} staged"
  (( modified   > 0 )) && changes="${changes:+$changes · }${modified} modified"
  (( untracked  > 0 )) && changes="${changes:+$changes · }${untracked} untracked"
  [[ -z "$changes" ]] && changes="✓ clean"
  return 0
}

# Ends `gitwt list` with how to drop the records of worktrees whose folders are gone: one
# `gitwt remove <name>` per stale worktree, each named by its branch, or its old path.
_gitwt_stale_tip() {
  local name
  echo ""
  echo "Tip: some worktrees' folders are gone. To drop their records:"
  for name in "$@"; do echo "  gitwt remove $(_gitwt_shq "$name")"; done
}
