# gitwt: paths and files. Sourced by gitwt.sh; no git in here. Works in zsh and bash 4+.

# -----------------------------------------------------------------------------
# MARK: - reading paths
# -----------------------------------------------------------------------------

# Whether <arg> is written as a path: . .. or starting with / ./ ../ ~. Anything else is a
# branch name.
_gitwt_is_path() {
  case "$1" in
    .|..|/*|./*|../*|"~"|"~/"*) return 0 ;;
  esac
  return 1
}

# Prints <path> with a leading ~ expanded to your home folder, as a shell would expand it
# unquoted: ~ and ~/x, not ~user.
_gitwt_expand_tilde() {
  case "$1" in
    "~") printf '%s\n' "$HOME" ;;
    "~/"*) printf '%s\n' "$HOME/${1#"~/"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Prints <path> as an absolute path, with ~ expanded and . and .. resolved, without
# following symlinks.
_gitwt_abs_path() {
  local p
  p="$(_gitwt_expand_tilde "$1")"
  [[ "$p" == /* ]] || p="$PWD/$p"
  _gitwt_normalize_path "$p"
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

# Prints the physical path of an existing folder, or nothing. cd's own output (from CDPATH,
# or a zsh chpwd hook that prints) is dropped, so only the path is printed.
_gitwt_physical() {
  [[ -d "$1" ]] && (cd -- "$1" >/dev/null 2>&1 && pwd -P)
}

# Prints the physical path of a folder that may no longer exist: its parent's physical path
# plus its name. Prints nothing when the parent doesn't exist either.
_gitwt_physical_of_gone() {
  local parent="${1%/*}"
  parent="$(_gitwt_physical "${parent:-/}")" || return 1
  [[ -n "$parent" ]] && printf '%s/%s\n' "${parent%/}" "${1##*/}"
}

# _gitwt_home_path <path> [<home>...]
# Sets the caller's `shown` to <path> as `gitwt list` shows it (LS-5): with your home folder
# written ~, as in ~/code/x, so it can be pasted into cd or gitwt from anywhere; any other
# path as it is. The home folder is $HOME, or each <home> given, such as $HOME's physical
# path, since git records worktrees by their physical paths.
_gitwt_home_path() {
  local p="$1" home
  shift
  (( $# )) || set -- "$HOME"
  shown="$p"
  for home in "$@"; do
    home="${home%/}"
    [[ -n "$home" ]] || continue
    if [[ "$p" == "$home" ]]; then shown="~"; return 0; fi
    if [[ "$p" == "$home/"* ]]; then shown="~/${p#"$home/"}"; return 0; fi
  done
  return 0
}

# -----------------------------------------------------------------------------
# MARK: - folders and files
# -----------------------------------------------------------------------------

# Prints <path>, or its nearest ancestor that exists.
_gitwt_existing_ancestor() {
  local p="$1"
  while [[ ! -e "$p" && "$p" != "/" ]]; do p="$(dirname "$p")"; done
  printf '%s\n' "$p"
}

# Prints the mount point a path is on (or would be on, for a path that doesn't exist yet).
_gitwt_mount_of() {
  local p="$1"
  while [[ ! -e "$p" ]]; do p="$(dirname "$p")"; done
  df -P "$p" 2>/dev/null | awk 'NR == 2 { for (i = 6; i <= NF; i++) printf "%s%s", $i, (i < NF ? " " : "\n") }'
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

# Creates folder <dir> and any missing parents. Sets the caller's `made_top` to the topmost
# folder it created, or "" when <dir> already existed, so that
# `_gitwt_remove_created_dirs <dir> "$made_top"` undoes it. If mkdir fails, undoes what it
# made and returns 1.
_gitwt_make_parents() {
  made_top=""
  [[ -d "$1" ]] && return 0
  made_top="$1"
  while [[ ! -d "$(dirname "$made_top")" ]]; do made_top="$(dirname "$made_top")"; done
  mkdir -p "$1" && return 0
  _gitwt_remove_created_dirs "$1" "$made_top"
  made_top=""
  return 1
}

# Whether the current folder is <dir> (a physical path) or inside it, comparing physical
# paths and whole components, so feature-x-2 isn't inside feature-x. Sets the caller's
# `inside_rest` to the part below <dir>: "" at <dir> itself, "/src" in its src folder.
_gitwt_in_dir() {
  local here
  here="$(pwd -P)"
  inside_rest=""
  [[ "$here" == "$1" ]] && return 0
  [[ "$here" == "$1/"* ]] || return 1
  inside_rest="${here#"$1"}"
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
