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

# Prints the physical path of an existing folder, or nothing.
_gitwt_physical() {
  [[ -d "$1" ]] && (cd "$1" 2>/dev/null && pwd -P)
}

# Sets the caller's `rel` to <path> relative to <parent>, when it's inside it.
_gitwt_rel_path() {
  rel="$1"
  [[ "$1" == "$2/"* ]] && rel="${1#"$2/"}"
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

# Whether two paths hold the same file: same contents, or symlinks with the same target.
_gitwt_same_file() {
  local a="$1" b="$2"
  if [[ -L "$a" || -L "$b" ]]; then
    [[ -L "$a" && -L "$b" && "$(readlink "$a")" == "$(readlink "$b")" ]]
    return
  fi
  [[ -f "$a" && -f "$b" ]] && cmp -s "$a" "$b"
}
