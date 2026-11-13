#!/usr/bin/env bash
# gitwt - A friendly git worktree CLI wrapper
# Source this file in your .zshrc or .bashrc:
#   source ~/.config/gitwt/gitwt.sh

gitwt() {
  local GITWT_VERSION="0.2.0"

  # gitwt needs zsh or bash 4+. In bash 3.2 (macOS's /bin/bash), parts of it fail with
  # cryptic errors or show wrong values, so stop every command here and say so. The
  # guide, not this message, covers the ways to get a supported shell.
  if [[ -n "${BASH_VERSION:-}" ]] && (( BASH_VERSINFO[0] < 4 )); then
    echo "gitwt doesn't support bash $BASH_VERSION; it needs zsh, or bash 4 or newer." >&2
    echo "See https://ashikahmad.github.io/gitwt/docs/#whats-supported" >&2
    return 1
  fi

  local cmd="${1:-help}"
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
# MARK: - helpers
# -----------------------------------------------------------------------------

_gitwt_main_repo_root() {
  # Always returns the main repo root, whether called from main or a worktree
  git worktree list --porcelain 2>/dev/null \
    | awk 'NR==1 { sub(/^worktree /, ""); print; exit }'
}

# Flattens a branch name into one folder name, e.g. fix/a/b → fix-a-b
_gitwt_branch_slug() {
  echo "${1//\//-}"
}

# Resolves ".", ".." and repeated or trailing slashes in an absolute path,
# without touching the filesystem (the path usually doesn't exist yet)
_gitwt_normalize_path() {
  printf '%s\n' "$1" | awk '{
    n = split($0, parts, "/")
    depth = 0
    for (i = 1; i <= n; i++) {
      if (parts[i] == "" || parts[i] == ".") continue
      if (parts[i] == "..") { if (depth > 0) depth--; continue }
      stack[++depth] = parts[i]
    }
    out = ""
    for (i = 1; i <= depth; i++) out = out "/" stack[i]
    print (out == "" ? "/" : out)
  }'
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

# A worktree inside the main repo shows up there as untracked unless it's ignored
_gitwt_note_if_untracked_in_repo() {
  local worktree_path="$1"

  local main_root
  main_root="$(_gitwt_main_repo_root)"
  [[ "$worktree_path" == "$main_root/"* ]] || return 0
  git -C "$main_root" check-ignore -q "$worktree_path" && return 0

  local rel="${worktree_path#"$main_root/"}"
  echo "Note: $rel is inside the main repo and not ignored, so it shows as untracked there." >&2
  echo "To hide it on this machine, run in the main repo: echo '${rel%%/*}/' >> .git/info/exclude" >&2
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
      echo "Tip: remove it with 'git worktree remove $worktree_path', or rename '$branch'." >&2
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

# -----------------------------------------------------------------------------
# MARK: - arguments and targets
# -----------------------------------------------------------------------------

_GITWT_COMMANDS=(new switch remove move list version help)

# Prints a command's usage and what it does. Aliases give their command's usage.
_gitwt_usage() {
  case "$1" in
    new)
      echo "Usage: gitwt new <branch> [--from <base>] [--fetch]"
      echo "Makes sure <branch> has a worktree, then cd's into it. <remote>/<branch> means that"
      echo "remote's branch. --from sets where a new branch starts; --fetch fetches first." ;;
    switch|sw)
      echo "Usage: gitwt switch <branch>      (alias: sw)"
      echo "cd's into that branch's worktree. To go to a folder, use cd." ;;
    remove|rm)
      echo "Usage: gitwt remove <branch or path> [--branch] [--force]      (alias: rm)"
      echo "Removes that worktree. --branch also deletes the branch, only if no commits would be"
      echo "lost; --force goes ahead even if files or (with --branch) commits are lost." ;;
    move|mv)
      echo "Usage: gitwt move <branch or path> [<new path>]      (alias: mv)"
      echo "Moves that worktree to <new path>, or to where gitwt.path puts the branch." ;;
    list|ls)
      echo "Usage: gitwt list [-l | -s]      (alias: ls)"
      echo "Shows every worktree. -l adds each one's changes; -s is branch and path only." ;;
    version)
      echo "Usage: gitwt version      (also: gitwt -v, gitwt --version)"
      echo "Prints the gitwt version." ;;
    help)
      echo "Usage: gitwt help [<command>]      (also: gitwt -h, gitwt --help, gitwt <command> --help)"
      echo "Prints the command summary, or one command's usage." ;;
  esac
}

# Fails with <message> and the command's usage, on stderr.
_gitwt_usage_error() {
  echo "Error: $2" >&2
  _gitwt_usage "$1" >&2
  return 1
}

# Parses a command's arguments. Call as:
#   _gitwt_parse_args <command> <max positional> <flag>... -- "$@"
# A flag is `--fetch`, `--from=` (takes a value) or `-l|--long` (several spellings). Sets the
# caller's `pos` array (the arguments) and `opts` associative array, keyed by the flag's last
# spelling without dashes (`opts[from]`, `opts[long]`). Returns 2 after printing the usage for
# -h or --help, and 1 after an error.
_gitwt_parse_args() {
  local cmd="$1" max="$2"
  shift 2
  local -a flags
  flags=()
  while (( $# > 0 )) && [[ "$1" != "--" ]]; do flags+=("$1"); shift; done
  shift

  local a name val has_val f spellings key takes found only_args=0
  while (( $# > 0 )); do
    a="$1"; shift
    if (( only_args )) || [[ "$a" != -?* ]]; then
      pos+=("$a"); continue
    fi
    case "$a" in
      --) only_args=1; continue ;;
      -h|--help) _gitwt_usage "$cmd"; return 2 ;;
    esac

    name="${a%%=*}" val="" has_val=0
    [[ "$a" == *=* ]] && { val="${a#*=}"; has_val=1; }
    found=0
    for f in "${flags[@]}"; do
      spellings="${f%=}"
      [[ "|$spellings|" == *"|$name|"* ]] || continue
      found=1
      takes=0; [[ "$f" == *= ]] && takes=1
      key="${spellings##*|}"; key="${key#-}"; key="${key#-}"
      break
    done
    (( found )) || { _gitwt_usage_error "$cmd" "unknown option '$name'."; return 1; }

    if (( takes )); then
      if (( ! has_val )); then
        if (( $# == 0 )) || [[ -z "$1" || "$1" == -* ]]; then
          _gitwt_usage_error "$cmd" "$name needs a value."; return 1
        fi
        val="$1"; shift
      elif [[ -z "$val" ]]; then
        _gitwt_usage_error "$cmd" "$name needs a value."; return 1
      fi
      if [[ -n "${opts[$key]+x}" && "${opts[$key]}" != "$val" ]]; then
        _gitwt_usage_error "$cmd" "$name was given twice, as '${opts[$key]}' and '$val'."; return 1
      fi
      opts[$key]="$val"
    else
      (( has_val )) && { _gitwt_usage_error "$cmd" "$name doesn't take a value."; return 1; }
      opts[$key]=1
    fi
  done

  if (( ${#pos[@]} > max )); then
    _gitwt_usage_error "$cmd" "too many arguments."; return 1
  fi
  return 0
}

# Fails unless the current folder is inside a git repo.
_gitwt_require_repo() {
  git rev-parse --git-dir >/dev/null 2>&1 && return 0
  echo "Error: not inside a git repo." >&2
  return 1
}

# Prints the command closest to <typo>, if there's one clear match (edit distance 1 or 2,
# with swapped letters counting as 1, and no tie).
_gitwt_closest_command() {
  printf '%s\n' "${_GITWT_COMMANDS[@]}" | awk -v typo="$1" '
    function dist(a, b,   i, j, la, lb, d, cost, v) {
      la = length(a); lb = length(b)
      for (i = 0; i <= la; i++) d[i, 0] = i
      for (j = 0; j <= lb; j++) d[0, j] = j
      for (i = 1; i <= la; i++) for (j = 1; j <= lb; j++) {
        cost = substr(a, i, 1) == substr(b, j, 1) ? 0 : 1
        v = d[i-1, j] + 1
        if (d[i, j-1] + 1 < v) v = d[i, j-1] + 1
        if (d[i-1, j-1] + cost < v) v = d[i-1, j-1] + cost
        if (i > 1 && j > 1 && substr(a, i, 1) == substr(b, j-1, 1) && substr(a, i-1, 1) == substr(b, j, 1) && d[i-2, j-2] + 1 < v) v = d[i-2, j-2] + 1
        d[i, j] = v
      }
      return d[la, lb]
    }
    { n = dist(typo, $0); if (n < best || best == "") { best = n; name = $0; ties = 0 } else if (n == best) ties++ }
    END { if (best != "" && best <= 2 && !ties) print name }
  '
}

# Quotes <string> for pasting into a shell, only when it needs it.
_gitwt_shq() {
  if [[ "$1" =~ ^[A-Za-z0-9_./@%+=:,-]+$ ]]; then printf '%s' "$1"; else _gitwt_quote "$1"; fi
}

# Whether <arg> is written as a path: . .. or starting with / ./ ../ ~. Anything else is a
# branch name.
_gitwt_is_path() {
  case "$1" in
    .|..|/*|./*|../*|"~"|"~/"*) return 0 ;;
  esac
  return 1
}

# Prints <path> as an absolute path, with ~ expanded and . and .. resolved, without
# following symlinks.
_gitwt_abs_path() {
  local p="$1"
  case "$p" in
    "~") p="$HOME" ;;
    "~/"*) p="$HOME/${p#"~/"}" ;;
  esac
  [[ "$p" == /* ]] || p="$PWD/$p"
  _gitwt_normalize_path "$p"
}

# Prints the physical path of an existing folder, or nothing.
_gitwt_physical() {
  [[ -d "$1" ]] && (cd "$1" 2>/dev/null && pwd -P)
}

# Finds the worktree <target> names, for <command> (switch, remove or move). On success sets
# the caller's t_path, t_branch (empty when detached), t_kind (branch, detached or stale),
# t_locked (`locked` or empty) and t_main (1 for the main repo). A stale worktree is only
# returned to `remove`. On failure prints why and what to run instead, and returns 1.
_gitwt_resolve_target() {
  local cmd="$1" target="$2"
  local main_root="" entry f_label f_path f_kind f_head f_locked n=0
  local -a rows
  rows=()
  _gitwt_read_worktrees
  t_path="" t_branch="" t_kind="" t_locked="" t_main=0

  local found="" found_n=0
  if _gitwt_is_path "$target"; then
    if [[ "$cmd" == switch ]]; then
      echo "Error: switch takes a branch; to go to a folder, use: cd $(_gitwt_shq "$target")" >&2
      return 1
    fi
    local want want_phys row_phys inside="" inside_len=0
    want="$(_gitwt_abs_path "$target")"
    want_phys="$(_gitwt_physical "$want")"
    for entry in "${rows[@]}"; do
      n=$((n + 1))
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == bare ]] && continue
      row_phys="$(_gitwt_physical "$f_path")"
      if [[ "$f_path" == "$want" || ( -n "$want_phys" && ( "$f_path" == "$want_phys" || "$row_phys" == "$want_phys" ) ) ]]; then
        found="$entry" found_n=$n
        break
      fi
      if [[ -n "$want_phys" && -n "$row_phys" && "$want_phys" == "$row_phys/"* ]] && (( ${#row_phys} > inside_len )); then
        inside="$f_path" inside_len=${#row_phys}
      fi
    done
    if [[ -z "$found" ]]; then
      if [[ -n "$inside" ]]; then
        echo "Error: $target is inside a worktree, not its top folder: $inside" >&2
        echo "To $cmd the whole worktree: gitwt $cmd $(_gitwt_shq "$inside")" >&2
      else
        echo "Error: not a worktree of this repo: $want" >&2
        echo "To see them all: gitwt list" >&2
      fi
      return 1
    fi
  else
    for entry in "${rows[@]}"; do
      n=$((n + 1))
      _gitwt_row_fields "$entry"
      if [[ "$f_kind" == branch && "$f_label" == "$target" ]]; then
        found="$entry" found_n=$n
        break
      fi
    done
    # A stale row's label is "(stale)", so look its branch up from git's records
    if [[ -z "$found" ]] && git show-ref --verify --quiet "refs/heads/$target"; then
      local stale_path
      stale_path="$(_gitwt_stale_path_of "$target")"
      if [[ -n "$stale_path" ]]; then
        n=0
        for entry in "${rows[@]}"; do
          n=$((n + 1))
          _gitwt_row_fields "$entry"
          [[ "$f_path" == "$stale_path" ]] && { found="$entry" found_n=$n; break; }
        done
      fi
    fi
    [[ -n "$found" ]] || { _gitwt_explain_no_worktree "$cmd" "$target"; return 1; }
  fi

  _gitwt_row_fields "$found"
  t_path="$f_path" t_kind="$f_kind" t_locked="$f_locked"
  (( found_n == 1 )) && t_main=1
  if [[ "$f_kind" == branch ]]; then t_branch="$f_label"
  elif [[ "$f_kind" == stale ]]; then t_branch="$(_gitwt_branch_at "$f_path")"
  fi

  if [[ "$t_kind" == stale && "$cmd" != remove ]]; then
    echo "Error: the worktree's folder is gone: $t_path" >&2
    echo "To drop that record: gitwt remove $(_gitwt_shq "${t_branch:-$t_path}")" >&2
    return 1
  fi
  return 0
}

# Prints the branch git's records have checked out at <path>, or nothing.
_gitwt_branch_at() {
  git worktree list --porcelain 2>/dev/null | GITWT_TARGET="$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^branch /   { if (path == target) { b = substr($0, 8); sub(/^refs\/heads\//, "", b); print b; exit } }
  '
}

# Prints the path of a stale worktree that has <branch> checked out, or nothing.
_gitwt_stale_path_of() {
  git worktree list --porcelain 2>/dev/null | GITWT_TARGET="refs/heads/$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^branch /   { if (substr($0, 8) == target) { print path; exit } }
  ' | while IFS= read -r p; do [[ -d "$p" ]] || printf '%s\n' "$p"; done
}

# Explains why branch-like <target> names no worktree, for <command> (TGT-6 to TGT-9, TGT-11).
_gitwt_explain_no_worktree() {
  local cmd="$1" target="$2" q
  q="$(_gitwt_shq "$target")"

  # The label `list` shows for a detached worktree
  local sha="${target#"(detached:"}" p
  sha="${sha%")"}"
  if [[ "$target" == "(detached:"*")" && -n "$sha" && "$sha" != *[!0-9a-f]* ]]; then
    p="$(git worktree list --porcelain 2>/dev/null | GITWT_SHA="$sha" awk '
      BEGIN        { sha = ENVIRON["GITWT_SHA"] }
      /^worktree / { path = substr($0, 10) }
      /^HEAD /     { head = substr($0, 6) }
      /^detached/  { if (index(head, sha) == 1) { print path; exit } }
    ')"
    if [[ -n "$p" ]]; then
      echo "Error: '$target' is the label 'gitwt list' shows for a detached worktree, not its name." >&2
      if [[ "$cmd" == switch ]]; then echo "To go there: cd $(_gitwt_shq "$p")" >&2
      else echo "To name it by its path: gitwt $cmd $(_gitwt_shq "$p")" >&2
      fi
      return 0
    fi
  fi

  if git show-ref --verify --quiet "refs/heads/$target"; then
    echo "Error: '$target' has no worktree." >&2
    if [[ "$cmd" == remove ]]; then echo "To delete the branch: gitwt remove $q --branch" >&2
    else echo "To make one: gitwt new $q" >&2
    fi
    return 0
  fi

  # <remote>/<x>: worktrees hold local branches
  local remote rest
  if _gitwt_split_remote "$target"; then
    remote="$_gitwt_remote" rest="$_gitwt_rest"
    if [[ -n "$rest" ]]; then
      echo "Error: '$target' names a branch on '$remote', and worktrees hold local branches." >&2
      if [[ -n "$(_gitwt_worktree_of_branch "$rest")" ]]; then
        echo "For your local '$rest': gitwt $cmd $(_gitwt_shq "$rest")" >&2
      elif [[ "$cmd" == switch ]]; then
        echo "To make a worktree for it: gitwt new $q" >&2
      fi
      return 0
    fi
  fi

  if [[ -n "$(git for-each-ref --format='%(refname)' "refs/remotes/*/$target" 2>/dev/null | grep -v '/HEAD$' | head -1)" ]]; then
    echo "Error: '$target' isn't a local branch, so it has no worktree; it's only on a remote." >&2
    [[ "$cmd" == switch ]] && echo "To work on it: gitwt new $q" >&2
    return 0
  fi

  # A PATH as `gitwt list` shows it
  local main_root="" entry f_label f_path f_kind f_head f_locked rel
  local -a rows
  rows=()
  _gitwt_read_worktrees
  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    _gitwt_rel_path "$f_path" "${main_root%/*}"
    if [[ "$rel" == "$target" || "$rel" == "${target%/}" ]]; then
      echo "Error: no branch named '$target'. It's the path 'gitwt list' shows for: $f_path" >&2
      if [[ "$cmd" == switch ]]; then echo "To go there: cd $(_gitwt_shq "$f_path")" >&2
      else echo "To name it by its path: gitwt $cmd $(_gitwt_shq "$f_path")" >&2
      fi
      return 0
    fi
  done

  echo "Error: no branch or worktree named '$target'." >&2
  echo "To see them all: gitwt list" >&2
}

# If <name> starts with a configured remote's name and a slash, sets _gitwt_remote and
# _gitwt_rest (the part after the slash) and returns 0. The longest remote name wins.
_gitwt_split_remote() {
  local r best=""
  _gitwt_remote="" _gitwt_rest=""
  while IFS= read -r r; do
    [[ -n "$r" && "$1" == "$r/"* && ${#r} -gt ${#best} ]] && best="$r"
  done < <(git remote 2>/dev/null)
  [[ -n "$best" ]] || return 1
  _gitwt_remote="$best" _gitwt_rest="${1#"$best/"}"
}

# Prints the path of the live worktree that has local <branch> checked out, or nothing.
_gitwt_worktree_of_branch() {
  local p
  p="$(git worktree list --porcelain 2>/dev/null | GITWT_TARGET="refs/heads/$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^branch /   { if (substr($0, 8) == target) { print path; exit } }
  ')"
  [[ -n "$p" && -d "$p" ]] && printf '%s\n' "$p"
  return 0
}

# -----------------------------------------------------------------------------
# MARK: - subcommands
# -----------------------------------------------------------------------------

_gitwt_unknown_command() {
  local close
  close="$(_gitwt_closest_command "$1")"
  echo "Error: unknown command '$1'." >&2
  [[ -n "$close" ]] && echo "Did you mean: gitwt $close" >&2
  echo "Commands: new, switch (sw), remove (rm), move (mv), list (ls), version, help" >&2
  return 1
}

_gitwt_version() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args version 0 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  echo "gitwt $GITWT_VERSION"
}

# -----------------------------------------------------------------------------
# MARK: - gitwt new: remotes and fetching
# -----------------------------------------------------------------------------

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
# has no upstream or tracks a local branch.
_gitwt_remote_upstream() {
  up_ref="$(git for-each-ref --format='%(upstream)' "refs/heads/$1" 2>/dev/null)"
  up_remote="$(git config --get "branch.$1.remote" 2>/dev/null)"
  [[ "$up_ref" == refs/remotes/* && -n "$up_remote" && "$up_remote" != "." ]]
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

# Fetches tag <tag> by name from <remote>, since a plain fetch skips tags no branch reaches
# and keeps an old copy of one that moved. Returns 0 when it's there now, 1 after an error,
# and 2 when the remote doesn't have it.
_gitwt_fetch_tag() {
  local remote="$1" tag="$2" out
  if out="$(git fetch "$remote" "refs/tags/${tag}:refs/tags/$tag" 2>&1)"; then return 0; fi
  [[ "$out" == *"couldn't find remote ref"* ]] && return 2
  if [[ "$out" == *"would clobber existing tag"* || "$out" == *"rejected"* ]]; then
    echo "Error: '$remote' has moved tag '$tag', and your copy is older." >&2
    echo "To take the remote's: git fetch $remote --force tag $(_gitwt_shq "$tag")" >&2
  else
    printf '%s\n' "$out" >&2
    echo "Error: couldn't fetch tag '$tag' from '$remote'." >&2
  fi
  return 1
}

# Sets the caller's `ahead` and `behind`: commits in <a> not in <b>, and in <b> not in <a>.
_gitwt_ahead_behind() {
  local counts
  counts="$(git rev-list --left-right --count "$1...$2" 2>/dev/null)" || { ahead=0; behind=0; return 1; }
  ahead="${counts%%[[:space:]]*}"; behind="${counts##*[[:space:]]}"
}

# -----------------------------------------------------------------------------
# MARK: - gitwt new: adding the worktree
# -----------------------------------------------------------------------------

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

# Adds a worktree for existing local <branch>, first moving it to <target-commit> when given
# (a fast-forward the caller has checked). If adding fails, the branch is put back. Once it's
# added, prints <note> and sets <upstream> as the branch's upstream, when given.
_gitwt_new_existing() {
  local branch="$1" target="$2" note="${3:-}" upstream="${4:-}" wt_dir old
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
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

# Drops the record of local <branch>'s stale worktree at <path> (NEW-2), so a fresh one can
# be added. Fails as RM-13 when it's locked.
_gitwt_new_drop_stale() {
  local branch="$1" wt_dir="$2"
  if _gitwt_is_locked "$wt_dir"; then
    echo "Error: '$branch' has a worktree record whose folder is gone, but it's locked: $wt_dir" >&2
    echo "If the lock is no longer needed: git worktree unlock $(_gitwt_shq "$wt_dir")" >&2
    return 1
  fi
  git worktree remove "$wt_dir" || return 1
  echo "'$branch' had a worktree whose folder is gone; dropped that record: $wt_dir"
}

# Prints the path of a worktree record for local <branch>, live or stale, or nothing.
_gitwt_record_of_branch() {
  git worktree list --porcelain 2>/dev/null | GITWT_TARGET="refs/heads/$1" awk '
    BEGIN        { target = ENVIRON["GITWT_TARGET"] }
    /^worktree / { path = substr($0, 10) }
    /^branch /   { if (substr($0, 8) == target) { print path; exit } }
  '
}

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
  if [[ -n "$record" ]]; then
    _gitwt_new_drop_stale "$branch" "$record" || return 1
  fi

  local target="" upstream=""
  if (( behind > 0 )); then
    target="$(git rev-parse "$rref")"
    note="Fast-forwarded '$branch' by $behind commit(s) to '$rname'."
  fi
  (( set_upstream )) && upstream="$rname"
  _gitwt_new_existing "$branch" "$target" "$note" "$upstream"
}

# Makes local <branch> track <remote>/<name>. Written to the config directly, since git
# refuses --track for a remote branch its fetch config doesn't cover (a single-branch clone).
_gitwt_set_upstream() {
  local branch="$1" rname="$2" r
  _gitwt_split_remote "$rname" || return 1
  git config "branch.$branch.remote" "$_gitwt_remote" \
    && git config "branch.$branch.merge" "refs/heads/$_gitwt_rest"
}

# Creates local <branch> tracking <remote-ref> (named <remote-name>) in a new worktree
# (NEW-7, NEW-11). <stale> is 1 when that remote wasn't fetched in this run.
_gitwt_new_track() {
  local branch="$1" rname="$2" stale="$3" wt_dir when=""
  (( stale )) && when=" (as of your last fetch)"
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
  echo "Creating '$branch' tracking '$rname'$when at: $wt_dir"
  git worktree add --no-track -b "$branch" "$wt_dir" "$rname" || return 1
  _gitwt_set_upstream "$branch" "$rname"
  _gitwt_finish_new "$wt_dir" "$branch"
}

# Creates new <branch> from <base-ref> (shown as <base-name>), with no upstream (NEW-25).
_gitwt_new_branch() {
  local branch="$1" base="$2" base_name="$3" wt_dir
  wt_dir="$(_gitwt_new_path "$branch")" || return 1
  echo "Creating new branch '$branch' from '$base_name' at: $wt_dir"
  git worktree add --no-track -b "$branch" "$wt_dir" "$base" || return 1
  _gitwt_finish_new "$wt_dir" "$branch"
}

# -----------------------------------------------------------------------------
# MARK: - gitwt new
# -----------------------------------------------------------------------------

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
    if _gitwt_split_remote "$b" && git show-ref --verify --quiet "refs/remotes/$b"; then
      echo "Note: using your local branch '$b', not the remote's '$_gitwt_rest'. To reach the remote's, rename yours: git branch -m $(_gitwt_shq "$b") <new-name>" >&2
    fi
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

  local q out
  q="$(_gitwt_shq "$branch")"
  if ! out="$(git check-ref-format --branch "$branch" 2>&1)"; then
    echo "Error: '$branch' isn't a valid branch name: ${out#fatal: }" >&2
    return 1
  fi

  # What <branch> names: your local branch; else, in the <remote>/<x> form, that remote's
  # branch x; else a bare name (a remote's branch, or a new one).
  local form x="$branch" remote=""
  if git show-ref --verify --quiet "refs/heads/$branch"; then
    form=local
    if [[ -n "$from" ]]; then
      echo "Error: '$branch' already exists, and --from is only for new branches." >&2
      echo "To use it: gitwt new $q" >&2
      return 1
    fi
    if _gitwt_split_remote "$branch" && git show-ref --verify --quiet "refs/remotes/$branch"; then
      echo "Note: using your local branch '$branch', not the remote's '$_gitwt_rest'. To reach the remote's, rename yours: git branch -m $q <new-name>" >&2
    fi
  elif _gitwt_split_remote "$branch"; then
    form=remote remote="$_gitwt_remote" x="$_gitwt_rest"
    if [[ "$x" == HEAD ]]; then
      echo "Error: '$branch' isn't a branch. Name the branch: gitwt new $remote/<branch>" >&2
      return 1
    fi
    if ! out="$(git check-ref-format --branch "$x" 2>&1)"; then
      echo "Error: '$x' isn't a valid branch name: ${out#fatal: }" >&2
      return 1
    fi
    if [[ -n "$from" ]]; then
      echo "Error: --from is only for new branches, and '$branch' isn't new." >&2
      echo "To work on it: gitwt new $q" >&2
      return 1
    fi
  else
    form=bare
  fi

  # Checks a fetch can't change (ALL-12), and the base of a new branch
  local -a known
  local r base_ref="" base_kind="" base_remote="" base_rest="" base_name="" cur=""
  known=()
  if [[ "$form" == bare ]]; then
    while IFS= read -r r; do [[ -n "$r" ]] && known+=("$r"); done < <(_gitwt_remotes_having "$x")
    if [[ -n "$from" ]]; then
      if (( ${#known[@]} > 0 && ! fetch )); then
        _gitwt_new_explain_exists "$branch" "${known[@]:0:1}" 0
        return 1
      fi
      _gitwt_new_base "$from" "$fetch" || return 1
      base_name="$from"
    else
      cur="$(git symbolic-ref --short -q HEAD 2>/dev/null)"
      if [[ -z "$cur" ]] && (( ${#known[@]} == 0 && ! fetch )); then
        echo "Error: no current branch to start from (you're on a detached HEAD)." >&2
        echo "To start from a branch or commit: gitwt new $q --from <branch or commit>" >&2
        return 1
      fi
    fi
  fi

  # Fetch first, then decide with what was fetched
  local fetched=" "
  if (( fetch )); then
    local -a remotes names
    remotes=(); names=("$x")
    local up_ref up_remote fr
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
        local bb=""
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
      local had_tag=0 rc=0
      [[ "$base_kind" == tag ]] && had_tag=1
      if [[ -n "$fr" ]]; then
        _gitwt_fetch_tag "$fr" "$from" || rc=$?
      else
        rc=2
      fi
      if (( rc == 1 )); then return 1
      elif (( rc == 2 )); then
        if (( had_tag )); then
          echo "Note: ${fr:-no remote} doesn't have tag '$from'; using yours." >&2
        else
          echo "Error: --from '$from': no branch, remote branch, tag or commit by that name${fr:+, here or on '$fr'}." >&2
          return 1
        fi
      fi
      base_kind=tag
    fi
  fi

  case "$form" in
    local)  _gitwt_new_local "$branch" "$fetch" ;;
    remote) _gitwt_new_remote "$remote" "$x" "$fetch" "$fetched" ;;
    bare)   _gitwt_new_bare "$branch" "$fetch" "$fetched" "$cur" ;;
  esac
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
  if [[ -n "$record" ]]; then
    _gitwt_new_drop_stale "$branch" "$record" || return 1
  fi
  _gitwt_new_existing "$branch" "" ""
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
    echo "Error: your '$x' tracks '${up_ref#refs/remotes/}', not '$remote/$x'." >&2
    echo "For your local '$x': gitwt new $(_gitwt_shq "$x")" >&2
    return 1
  fi
  local set_upstream=0
  [[ -z "$up_ref" ]] && set_upstream=1
  _gitwt_new_match_remote "$x" "$rref" "$remote/$x" "$set_upstream"
}

# NEW-7 to NEW-10, NEW-25 to NEW-39: a bare name that isn't a local branch.
_gitwt_new_bare() {
  local branch="$1" fetch="$2" fetched="$3" cur="$4" q r
  local -a known
  q="$(_gitwt_shq "$branch")"
  known=()
  while IFS= read -r r; do [[ -n "$r" ]] && known+=("$r"); done < <(_gitwt_remotes_having "$branch")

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

_gitwt_switch() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args switch 1 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  if [[ -z "${1:-}" ]]; then
    _gitwt_usage_error switch "gitwt switch needs a branch."
    return 1
  fi
  _gitwt_require_repo || return 1

  local t_path t_branch t_kind t_locked t_main
  _gitwt_resolve_target switch "$1" || return 1

  if [[ "$(pwd -P)" == "$(_gitwt_physical "$t_path")" ]]; then
    echo "Already at $t_path"
    return 0
  fi
  echo "Switching to worktree: $t_path"
  cd "$t_path" || return 1
}

# Quotes a string for pasting into a shell command.
_gitwt_quote() {
  local q="'"
  printf "'%s'" "${1//$q/$q\\$q$q}"
}

# Whether two paths hold the same file: same contents, or symlinks with the same target.
_gitwt_same_file() {
  local a="$1" b="$2"
  if [[ -L "$a" || -L "$b" ]]; then
    [[ -L "$a" && -L "$b" && "$(readlink "$a")" == "$(readlink "$b")" ]]
    return
  fi
  [[ -f "$a" && -f "$b" ]] && cmp -s "$a" "$b"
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
  echo "To remove it anyway and lose them: gitwt remove $branch --force" >&2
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

# For `remove --branch`: sets the caller's `lost` to the number of <branch>'s commits that
# aren't in its upstream, or, with no upstream or a gone one, in the main repo's current branch
# (its HEAD commit when detached), and `lost_vs` to the name of what it was compared with.
_gitwt_count_lost() {
  local branch="$1" main_root="$2" upstream compare
  upstream="$(git for-each-ref --format='%(upstream)' "refs/heads/$branch" 2>/dev/null)"
  if [[ "$upstream" == refs/remotes/* ]] && git show-ref --verify --quiet "$upstream"; then
    compare="$upstream" lost_vs="${upstream#refs/remotes/}"
  elif compare="$(git -C "$main_root" symbolic-ref -q HEAD 2>/dev/null)"; then
    lost_vs="${compare#refs/heads/}"
  else
    compare="$(git -C "$main_root" rev-parse HEAD)"
    lost_vs="the main repo's HEAD (${compare:0:7})"
  fi
  lost="$(git rev-list --count "$compare..refs/heads/$branch" 2>/dev/null)" || lost=0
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
  else
    echo "Branch '$branch' deleted."
  fi
}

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

  local main_root q lost=0 lost_vs=""
  main_root="$(_gitwt_main_repo_root)"
  q="$(_gitwt_shq "$target")"

  # RM-16: --branch on a branch with no worktree deletes it by the same rules
  if (( delete_branch )) && ! _gitwt_is_path "$target" \
      && git show-ref --verify --quiet "refs/heads/$target" \
      && [[ -z "$(git worktree list --porcelain | GITWT_TARGET="refs/heads/$target" awk '$0 == "branch " ENVIRON["GITWT_TARGET"]')" ]]; then
    _gitwt_count_lost "$target" "$main_root"
    if (( lost > 0 && ! force )); then
      _gitwt_explain_lost "$target" "$lost" "$lost_vs" "$q"
      return 1
    fi
    _gitwt_delete_branch "$target" "$lost" "$lost_vs" 0
    return
  fi

  local t_path t_branch t_kind t_locked t_main
  _gitwt_resolve_target remove "$target" || return 1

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
    echo "Error: that worktree is locked, so gitwt won't remove it: $t_path" >&2
    echo "If the lock is no longer needed: git worktree unlock $(_gitwt_shq "$t_path")" >&2
    return 1
  fi
  if (( delete_branch )); then
    _gitwt_count_lost "$t_branch" "$main_root"
    if (( lost > 0 && ! force )); then
      _gitwt_explain_lost "$t_branch" "$lost" "$lost_vs" "$q"
      return 1
    fi
  fi

  # RM-12: a stale worktree's folder is already gone; drop just its record
  if [[ "$t_kind" == stale ]]; then
    git worktree remove "$t_path" || return 1
    echo "Removed the record of a worktree whose folder was gone: $t_path"
    (( delete_branch )) && { _gitwt_delete_branch "$t_branch" "$lost" "$lost_vs" 1 || return 1; }
    return 0
  fi

  local wt_physical
  wt_physical="$(_gitwt_physical "$t_path")"

  if (( ! force )); then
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
  fi

  # Leave the worktree only now that removal goes ahead. Compare physical paths and whole
  # path components, so a symlinked path or a sibling like feature-x-2 isn't mistaken for it.
  local prev_dir="$PWD" inside=0 here
  here="$(pwd -P)"
  [[ "$here" == "$wt_physical" || "$here" == "$wt_physical/"* ]] && inside=1
  if (( inside )); then
    echo "Currently inside worktree — returning to main repo: $main_root"
    cd "$main_root" || return 1
  fi

  echo "Removing worktree: $t_path"
  local removed=0
  if (( force )); then
    git worktree remove --force "$t_path" && removed=1
  else
    git worktree remove "$t_path" && removed=1
  fi
  if (( ! removed )); then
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

# Explains RM-10: deleting <branch> would lose <lost> commits not in <lost_vs>.
_gitwt_explain_lost() {
  local branch="$1" lost="$2" lost_vs="$3" q="$4"
  echo "Error: '$branch' has $lost commit(s) not in '$lost_vs', which deleting it would lose." >&2
  echo "To delete it anyway: gitwt remove $q --branch --force" >&2
  echo "To keep the branch: gitwt remove $q" >&2
}

# Prints the mount point a path is on (or would be on, for a path that doesn't exist yet).
_gitwt_mount_of() {
  local p="$1"
  while [[ ! -e "$p" ]]; do p="$(dirname "$p")"; done
  df -P "$p" 2>/dev/null | awk 'NR == 2 { for (i = 6; i <= NF; i++) printf "%s%s", $i, (i < NF ? " " : "\n") }'
}

# Prints <path>, or its nearest ancestor that exists.
_gitwt_existing_ancestor() {
  local p="$1"
  while [[ ! -e "$p" && "$p" != "/" ]]; do p="$(dirname "$p")"; done
  printf '%s\n' "$p"
}

# Removes the folders between <deepest> and <topmost> that gitwt created for a move that then
# failed, deepest first. Skips ones that were never made, and stops at any that isn't empty.
_gitwt_remove_created_dirs() {
  local d="$1" top="$2"
  while :; do
    if [[ -d "$d" ]]; then rmdir "$d" 2>/dev/null || return 0; fi
    [[ "$d" == "$top" || "$d" == "/" ]] && return 0
    d="$(dirname "$d")"
  done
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

_gitwt_move() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args move 2 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  set -- "${pos[@]}"
  local branch="${1:-}" dest="${2:-}"

  if [[ -z "$branch" ]]; then
    _gitwt_usage_error move "gitwt move needs a branch or a worktree's path."
    return 1
  fi
  _gitwt_require_repo || return 1

  local t_path t_branch t_kind t_locked t_main
  _gitwt_resolve_target move "$branch" || return 1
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
  branch="${t_branch:-$t_path}"
  local worktree_path="$t_path"

  local main_root wt_physical
  main_root="$(_gitwt_main_repo_root)"
  wt_physical="$(_gitwt_physical "$worktree_path")"
  if [[ -z "$wt_physical" ]]; then
    echo "Error: could not open the worktree at: $worktree_path" >&2
    return 1
  fi

  # The destination: the given path (into it, if it's an existing folder or ends in /),
  # or where gitwt.path puts this branch
  local auto=0
  if [[ -z "$dest" ]]; then
    auto=1
    dest="$(_gitwt_generate_path "$branch")" || return 1
  else
    [[ "$dest" == /* ]] || dest="$PWD/$dest"
    # The worktree's own folder, however it's written, means it's already there
    if [[ -d "$dest" && "$(cd "$dest" && pwd -P)" == "$wt_physical" ]]; then
      echo "'$branch' is already at: $worktree_path"
      return 0
    fi
    # An existing folder, or a path ending in /, means "into this folder". A symlink to a
    # folder is not followed: it's treated as the destination itself, which already exists.
    if [[ "$dest" == */ || ( -d "$dest" && ! -L "$dest" ) ]]; then
      dest="${dest%/}/$(basename "$worktree_path")"
    fi
    dest="$(_gitwt_normalize_path "$dest")"
  fi

  local dest_physical=""
  [[ -d "$dest" ]] && dest_physical="$(cd "$dest" && pwd -P)"
  if [[ "$dest" == "$worktree_path" || "$dest_physical" == "$wt_physical" ]]; then
    echo "'$branch' is already at: $worktree_path"
    return 0
  fi

  if [[ -e "$dest" || -L "$dest" ]]; then
    if (( auto )); then
      _gitwt_explain_existing_path "$branch" "$dest"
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
  ancestor_physical="$(cd "$ancestor" && pwd -P)"
  if [[ "$dest" == "$worktree_path/"* || "$dest" == "$wt_physical/"* \
        || "$ancestor_physical" == "$wt_physical" || "$ancestor_physical" == "$wt_physical/"* ]]; then
    echo "Error: can't move a worktree into itself: $dest" >&2
    return 1
  fi

  if _gitwt_is_locked "$worktree_path"; then
    echo "Error: '$branch' is locked, so git won't move it." >&2
    echo "Tip: if the lock is no longer needed, run 'git worktree unlock $worktree_path', then move it again." >&2
    return 1
  fi

  if [[ "$(_gitwt_mount_of "$worktree_path")" != "$(_gitwt_mount_of "$dest")" ]]; then
    echo "Error: $dest is on a different drive, and git can only move a worktree within one drive." >&2
    echo "Tip: push or commit your work, remove this worktree, then create it again there with: git worktree add $(_gitwt_quote "$dest") $branch" >&2
    return 1
  fi

  # git doesn't create missing parent folders. Remember the first one made, to tidy up on failure.
  local parent first_new=""
  parent="$(dirname "$dest")"
  if [[ ! -d "$parent" ]]; then
    first_new="$parent"
    while [[ ! -d "$(dirname "$first_new")" ]]; do first_new="$(dirname "$first_new")"; done
    if ! mkdir -p "$parent"; then
      _gitwt_remove_created_dirs "$parent" "$first_new"
      return 1
    fi
  fi

  local here inside=0 suffix=""
  here="$(pwd -P)"
  if [[ "$here" == "$wt_physical" || "$here" == "$wt_physical/"* ]]; then
    inside=1
    suffix="${here#"$wt_physical"}"
  fi

  echo "Moving '$branch' to: $dest"
  if ! git -C "$main_root" worktree move "$worktree_path" "$dest"; then
    [[ -n "$first_new" ]] && _gitwt_remove_created_dirs "$parent" "$first_new"
    if [[ -f "$worktree_path/.gitmodules" ]]; then
      echo "Tip: git can't move a worktree that contains submodules. Push or commit your work, remove it, then create it again there with: git worktree add $(_gitwt_quote "$dest") $branch" >&2
    fi
    return 1
  fi

  if (( inside )); then
    cd "$dest$suffix" 2>/dev/null || cd "$dest" || return 1
    echo "You were inside it, so you're now at: $PWD"
  fi
  _gitwt_note_if_untracked_in_repo "$dest"
  echo "Done. Files are unchanged. Anything that saved the old full path may need recreating or"
  echo "restarting: virtualenvs, build caches, absolute symlinks, or programs still running there."
}

# Rows are fields joined by the unit separator, a control character no real path contains,
# so paths with tabs or spaces survive.
_GITWT_US=$'\037'

# Reads `git worktree list --porcelain` once into the caller's `rows` array and `main_root`.
# Each row is label, path, kind (branch, detached, stale or bare), HEAD commit, and lock
# state (`locked` or empty), joined by $_GITWT_US.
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
          if [[ ! -d "$wt" ]]; then rows+=("(stale)$us$wt${us}stale$us$head$us$locked")
          elif [[ "$kind" == bare ]]; then rows+=("(bare)$us$wt${us}bare$us$us$locked")
          elif [[ -n "$branch" ]]; then rows+=("$branch$us$wt${us}branch$us$head$us$locked")
          else rows+=("(detached:${head:0:7})$us$wt${us}detached$us$head$us$locked")
          fi
        fi
        wt=""; head=""; branch=""; kind=""; locked="" ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
}

# Sets the caller's `f_label`, `f_path`, `f_kind`, `f_head` and `f_locked` from a row.
_gitwt_row_fields() {
  local rest="$1" us="$_GITWT_US"
  f_label="${rest%%"$us"*}"; rest="${rest#*"$us"}"
  f_path="${rest%%"$us"*}";  rest="${rest#*"$us"}"
  f_kind="${rest%%"$us"*}";  rest="${rest#*"$us"}"
  f_head="${rest%%"$us"*}";  f_locked="${rest#*"$us"}"
}

# Sets the caller's `current` to the worktree you're in: the deepest one containing the
# current folder. Sets a variable rather than printing, to avoid a subshell.
_gitwt_current_worktree() {
  local here="$PWD" here_physical entry f_label f_path f_kind f_head f_locked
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

# Sets the caller's `padded` to <text> followed by spaces up to <width> characters. printf pads
# by bytes in bash, which misaligns multi-byte characters such as ✓; this counts characters,
# which shells can only do in a UTF-8 locale. Under LC_ALL=C, rows with ✓ can be 2 short.
# Sets a variable rather than printing, to avoid a subshell for every cell.
_gitwt_pad() {
  local spaces="                                                                                "
  local pad=$(( $2 - ${#1} ))
  while (( pad > ${#spaces} )); do spaces="$spaces$spaces"; done
  (( pad < 0 )) && pad=0
  padded="$1${spaces:0:$pad}"
}

# Sets the caller's `rule` to a ─ line <width> characters long.
_gitwt_rule() {
  local k=0
  rule=""
  while (( k < $1 )); do rule="$rule─"; k=$((k + 1)); done
  return 0
}

# Sets the caller's `rel` to <path> relative to <parent>, when it's inside it.
_gitwt_rel_path() {
  rel="$1"
  [[ "$1" == "$2/"* ]] && rel="${1#"$2/"}"
  return 0
}

# Ends `gitwt list` with how to drop the records of worktrees whose folders are gone, one
# `gitwt remove` per stale worktree, named by its branch, or its old path when detached.
_gitwt_stale_tip() {
  local p b
  echo ""
  echo "Tip: some worktrees' folders are gone. To drop their records:"
  for p in "$@"; do
    b="$(_gitwt_branch_at "$p")"
    echo "  gitwt remove $(_gitwt_shq "${b:-$p}")"
  done
}

# `gitwt ls -s`: branch and path only, from a single `git worktree list` and no other git
# commands, with no header, for scripts.
_gitwt_list_short() {
  local main_root="" entry width=6 current rel mark padded
  local f_label f_path f_kind f_head f_locked
  local -a rows stale_paths
  rows=(); stale_paths=()
  _gitwt_read_worktrees
  if [[ -z "$main_root" ]]; then
    echo "Error: not inside a git repo." >&2
    return 1
  fi

  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    (( ${#f_label} > width )) && width=${#f_label}
  done
  _gitwt_current_worktree "${rows[@]}"

  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == stale ]] && stale_paths+=("$f_path")
    _gitwt_rel_path "$f_path" "${main_root%/*}"
    mark=" "
    [[ "$f_path" == "$current" ]] && mark="*"
    _gitwt_pad "$f_label" "$width"
    printf '%s %s  %s\n' "$mark" "$padded" "$rel"
  done

  if (( ${#stale_paths[@]} > 0 )); then _gitwt_stale_tip "${stale_paths[@]}"; fi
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

# `gitwt ls` and `gitwt ls -l`. The default reads git's records only: one `git worktree list`,
# one `git for-each-ref` for every branch's ahead/behind, and one `git log` for every
# worktree's last commit, so it stays instant however many worktrees there are. `-l` adds
# CHANGES, which needs a `git status` in each worktree and reads every file.
_gitwt_list_table() {
  local long="$1" us="$_GITWT_US"
  local main_root="" entry current rel mark padded rule n
  local f_label f_path f_kind f_head f_locked c_s c_m c_u c_c
  local -a rows heads stale_paths
  rows=(); heads=(); stale_paths=()
  _gitwt_read_worktrees
  if [[ -z "$main_root" ]]; then
    echo "Error: not inside a git repo." >&2
    return 1
  fi

  # Ahead/behind for the worktrees' branches, all in one command, against the last fetch.
  # Only those branches are asked for, so a repo with many other branches stays fast.
  # lstrip=2 gives the plain name even when a tag or remote ref has the same name, where
  # refname:short would say heads/<name>. Lookups use associative arrays: matching patterns
  # against one long string is slow in zsh.
  local line name upstream track
  local -A tracks ages counts
  local -a branch_refs
  branch_refs=()
  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == branch ]] && branch_refs+=("refs/heads/$f_label")
  done
  if (( ${#branch_refs[@]} > 0 )); then
    while IFS= read -r line; do
      tracks[${line%%"$us"*}]="${line#*"$us"}"
    done < <(git for-each-ref --format="%(refname:lstrip=2)$us%(upstream)$us%(upstream:track)" "${branch_refs[@]}" 2>/dev/null)
  fi

  # The last commit of every worktree at once
  for entry in "${rows[@]}"; do
    _gitwt_row_fields "$entry"
    # An all-zero ID (40 or 64 digits) means a branch with no commits yet
    [[ "$f_head" == *[!0]* ]] && heads+=("$f_head")
  done
  if (( ${#heads[@]} > 0 )); then
    while IFS= read -r line; do
      ages[${line%%"$us"*}]="${line#*"$us"}"
    done < <(git log --no-walk --ignore-missing --format="%H$us%cr" "${heads[@]}" 2>/dev/null)
  fi

  # CHANGES, for -l only
  local scan=0
  if (( long )); then
    for entry in "${rows[@]}"; do
      _gitwt_row_fields "$entry"
      [[ "$f_kind" == branch || "$f_kind" == detached ]] && scan=1
    done
  fi
  if (( scan )); then
    # $(...), not < <(...): in interactive zsh a process substitution doesn't get Ctrl-C,
    # so the git status runs would carry on in the background after you interrupt.
    local raw
    n=0
    # The loop uses `if`, not `&&`, so its last command never fails: with pipefail on, a
    # failing loop would fail the whole pipeline.
    raw="$(
      for entry in "${rows[@]}"; do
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
  fi

  # Each row's cells: label, sync, changes, age, path, suffix
  local -a table
  table=()
  local w_branch=6 w_sync=4 w_changes=7 w_age=11 w_path=4 sync changes age suffix found ahead behind
  _gitwt_current_worktree "${rows[@]}"
  n=0
  for entry in "${rows[@]}"; do
    n=$((n + 1))
    _gitwt_row_fields "$entry"
    [[ "$f_kind" == stale ]] && stale_paths+=("$f_path")

    sync="-"
    if [[ "$f_kind" == branch && -n "${tracks[$f_label]+x}" ]]; then
      found="${tracks[$f_label]}"
      upstream="${found%%"$us"*}"; track="${found#*"$us"}"
      if [[ -n "$upstream" && "$track" != "[gone]" ]]; then
        if [[ -z "$track" ]]; then
          sync="✓ clean"
        else
          ahead=""; behind=""
          [[ "$track" == *"ahead "* ]] && { ahead="${track#*ahead }"; ahead="${ahead%%[],]*}"; }
          [[ "$track" == *"behind "* ]] && { behind="${track#*behind }"; behind="${behind%%[],]*}"; }
          sync=""
          [[ -n "$ahead" ]]  && sync="$ahead ahead"
          [[ -n "$behind" ]] && sync="${sync:+$sync · }$behind behind"
        fi
      fi
    fi

    age="-"
    [[ -n "$f_head" && -n "${ages[$f_head]+x}" ]] && age="${ages[$f_head]}"

    changes="-"
    if (( long )) && [[ -n "${counts[$n]+x}" ]]; then
      found="${counts[$n]}"
      if [[ "$found" == "?" ]]; then
        changes="?"
      else
        read -r c_s c_m c_u c_c <<< "$found"
        _gitwt_changes_text "$c_s" "$c_m" "$c_u" "$c_c"
      fi
    fi

    _gitwt_rel_path "$f_path" "${main_root%/*}"
    suffix=""
    [[ -n "$f_locked" ]] && suffix="   (locked)"
    mark=" "
    [[ "$f_path" == "$current" ]] && mark="*"

    table+=("$mark$us$f_label$us$sync$us$changes$us$age$us$rel$us$suffix")
    (( ${#f_label} > w_branch  )) && w_branch=${#f_label}
    (( ${#sync}    > w_sync    )) && w_sync=${#sync}
    (( ${#changes} > w_changes )) && w_changes=${#changes}
    (( ${#age}     > w_age     )) && w_age=${#age}
    (( ${#rel}     > w_path    )) && w_path=${#rel}
  done

  local c_branch c_sync c_changes c_age r_branch r_sync r_changes r_age
  _gitwt_pad BRANCH "$w_branch";       c_branch="$padded"
  _gitwt_pad SYNC "$w_sync";           c_sync="$padded"
  _gitwt_pad CHANGES "$w_changes";     c_changes="$padded"
  _gitwt_pad "LAST COMMIT" "$w_age";   c_age="$padded"
  _gitwt_rule "$w_branch";  r_branch="$rule"
  _gitwt_rule "$w_sync";    r_sync="$rule"
  _gitwt_rule "$w_changes"; r_changes="$rule"
  _gitwt_rule "$w_age";     r_age="$rule"
  _gitwt_rule "$w_path"
  if (( long )); then
    printf '  %s   %s   %s   %s   %s\n' "$c_branch" "$c_sync" "$c_changes" "$c_age" "PATH"
    printf '  %s   %s   %s   %s   %s\n' "$r_branch" "$r_sync" "$r_changes" "$r_age" "$rule"
  else
    printf '  %s   %s   %s   %s\n' "$c_branch" "$c_sync" "$c_age" "PATH"
    printf '  %s   %s   %s   %s\n' "$r_branch" "$r_sync" "$r_age" "$rule"
  fi

  local rest
  for entry in "${table[@]}"; do
    rest="$entry"
    mark="${rest%%"$us"*}";    rest="${rest#*"$us"}"
    f_label="${rest%%"$us"*}"; rest="${rest#*"$us"}"
    sync="${rest%%"$us"*}";    rest="${rest#*"$us"}"
    changes="${rest%%"$us"*}"; rest="${rest#*"$us"}"
    age="${rest%%"$us"*}";     rest="${rest#*"$us"}"
    rel="${rest%%"$us"*}";     suffix="${rest#*"$us"}"
    _gitwt_pad "$f_label" "$w_branch"; c_branch="$padded"
    _gitwt_pad "$sync" "$w_sync";      c_sync="$padded"
    _gitwt_pad "$age" "$w_age";        c_age="$padded"
    if (( long )); then
      _gitwt_pad "$changes" "$w_changes"; c_changes="$padded"
      printf '%s %s   %s   %s   %s   %s%s\n' "$mark" "$c_branch" "$c_sync" "$c_changes" "$c_age" "$rel" "$suffix"
    else
      printf '%s %s   %s   %s   %s%s\n' "$mark" "$c_branch" "$c_sync" "$c_age" "$rel" "$suffix"
    fi
  done

  if (( ${#stale_paths[@]} > 0 )); then _gitwt_stale_tip "${stale_paths[@]}"; fi
}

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

_gitwt_help() {
  local -a pos; local -A opts; pos=()
  _gitwt_parse_args help 1 -- "$@" || return $(( $? == 2 ? 0 : 1 ))
  if (( ${#pos[@]} > 0 )); then
    set -- "${pos[@]}"
    case "$1" in
      new|switch|sw|remove|rm|move|mv|list|ls|version|help) _gitwt_usage "$1"; return 0 ;;
      *) _gitwt_unknown_command "$1"; return 1 ;;
    esac
  fi
  cat <<'EOF'
gitwt — a friendly wrapper around git worktree
Full guide: https://ashikahmad.github.io/gitwt/docs/

USAGE
  gitwt <command> [args]

COMMANDS
  new <branch>                Make sure <branch> has a worktree, then cd into it:
                              your local branch; else the one remote branch of that
                              name, tracked; else a new branch from the current one.
                              <remote>/<branch> means that remote's branch, as your
                              local <branch>, fast-forwarded when that's safe.
                              Flags:
                                --from <base>   where a NEW branch starts: a branch,
                                                <remote>/<branch>, tag or commit
                                --fetch         fetch first and use the latest; it
                                                fails rather than move a checked-out
                                                branch or pick between diverged ones

  switch <branch>             cd into that branch's worktree (looked up from git, so it
                              works for any worktree, not just ones gitwt created).
                              To go to a folder, use cd. Alias: sw

  remove <branch or path>     Remove that worktree. A path names a worktree's top folder,
                              which is how to name a detached one. If you're inside it,
                              you end up in the main repo. Refuses if anything would be
                              lost: uncommitted work, submodules, or a file listed in
                              .worktreeinclude that was changed there or exists only
                              there; it says what to do. Alias: rm
                              Flags:
                                --branch        also delete the branch, only if none
                                                of its commits would be lost
                                --force         go ahead even if files, or (with
                                                --branch) commits, are lost

  move <branch or path> [<path>]
                              Move a worktree to another folder; everything in it moves
                              as is. Without <path>, moves it to where gitwt.path puts
                              the branch (e.g. after 'git branch -m'). If you're inside,
                              you move with it. Alias: mv

  list [-l | -s]              Show all worktrees with branch, ahead/behind upstream,
                              last commit and path, instantly, with * on the one
                              you're in. Alias: ls
                              Flags:
                                -l, --long      also count each worktree's changes
                                                (reads every file, so slower)
                                -s, --short     branch and path only, no header

  version                     Show the gitwt version. Also: gitwt --version, gitwt -v

  help [<command>]            Show this message, or one command's usage.
                              Also: gitwt <command> --help

NEW WORKTREE SETUP
  .worktreeinclude            Ignored files in the main repo that match this file
                              (gitignore syntax) are copied into each new worktree.
  .gitwt/post-create          Executable script run inside each new worktree, once
                              you've approved that version of it. Gets GITWT_BRANCH,
                              GITWT_WORKTREE and GITWT_MAIN_ROOT.
  git config gitwt.postCreate <path>
                              Run <path> (relative to the repo root) instead of
                              .gitwt/post-create. Set it to "" to turn setup off.

WORKTREE PATH LAYOUT
  By default, new worktrees are placed at:
    ../worktrees/<repoName>/<type>-<branch-name>

  Examples:
    gitwt new fix/checkin-timeout-issue-103
    → ../worktrees/awesomeRepo/fix-checkin-timeout-issue-103

    gitwt new feature/dark-mode
    → ../worktrees/awesomeRepo/feature-dark-mode

  To change this, set the gitwt.path git config to a template:
    git config --global gitwt.path '~/worktrees/{repo}/{slug}'   # all repos
    git config gitwt.path '.worktrees/{slug}'                    # this repo only

  Placeholders: {repo}, {slug} (feature-dark-mode), {branch} (feature/dark-mode).
  Must include {slug} or {branch}. Relative paths start from the main repo root.
  Use ~ for your home folder; shell variables such as $HOME aren't expanded.
  Existing worktrees stay where they are.

TYPICAL WORKFLOW
    gitwt ls                                        # see all worktrees
    gitwt new feature/dark-mode                     # new branch off current + worktree + cd in
    gitwt new feature/dark-mode --from develop      # branch off develop instead
    gitwt new feature/dark-mode --from main --fetch # fetch first, branch off the latest main
    gitwt new fix/existing-branch                   # existing branch — just attach worktree
    gitwt new origin/feature/review-me --fetch      # a remote's branch, as your local branch
    gitwt sw feature/dark-mode                      # jump into an existing worktree
    gitwt sw main                                   # jump to any branch
    gitwt remove feature/dark-mode                  # done — jumps back to main repo if needed

INSTALL AND UPDATE
  curl -fsSL https://raw.githubusercontent.com/ashikahmad/gitwt/main/install.sh | bash
EOF
}
