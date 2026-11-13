# gitwt: quoting, padding and tables. Sourced by gitwt.sh; no git in here. Works in zsh
# and bash 4+.

# Fields of a row (here, and in gitwt.sh's worktree rows) are joined by the unit separator,
# a control character no real path contains, so paths with tabs or spaces survive.
_GITWT_US=$'\037'

# -----------------------------------------------------------------------------
# MARK: - quoting
# -----------------------------------------------------------------------------

# Quotes a string for pasting into a shell command.
_gitwt_quote() {
  local q="'"
  printf "'%s'" "${1//$q/$q\\$q$q}"
}

# Quotes <string> for pasting into a shell, only when it needs it.
_gitwt_shq() {
  if [[ "$1" =~ ^[A-Za-z0-9_./@%+=:,-]+$ ]]; then printf '%s' "$1"; else _gitwt_quote "$1"; fi
}

# -----------------------------------------------------------------------------
# MARK: - padding and tables
# -----------------------------------------------------------------------------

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

# Prints a table. Each <row> is fields joined by $_GITWT_US: a prefix printed as is, then
# <columns> cells, then optionally a tail printed right after the last cell. The first row is
# the header, with a ─ rule under each column. Cells are padded to their column's width in
# characters, with 3 spaces between columns; the last column isn't padded.
_gitwt_table() {
  local columns="$1" us="$_GITWT_US" row rest cell k line padded rule prefix header=1
  shift
  local -A width
  for (( k = 0; k < columns; k++ )); do width[$k]=0; done

  for row in "$@"; do
    rest="${row#*"$us"}"
    for (( k = 0; k < columns; k++ )); do
      cell="${rest%%"$us"*}"
      if [[ "$rest" == *"$us"* ]]; then rest="${rest#*"$us"}"; else rest=""; fi
      (( ${#cell} > ${width[$k]} )) && width[$k]=${#cell}
    done
  done

  for row in "$@"; do
    prefix="${row%%"$us"*}" rest="${row#*"$us"}" line="${row%%"$us"*}"
    for (( k = 0; k < columns; k++ )); do
      cell="${rest%%"$us"*}"
      if [[ "$rest" == *"$us"* ]]; then rest="${rest#*"$us"}"; else rest=""; fi
      if (( k + 1 < columns )); then _gitwt_pad "$cell" "${width[$k]}"; line="$line$padded   "
      else line="$line$cell"
      fi
    done
    printf '%s%s\n' "$line" "$rest"
    if (( header )); then
      header=0 line="$prefix"
      for (( k = 0; k < columns; k++ )); do
        _gitwt_rule "${width[$k]}"
        line="$line$rule"
        (( k + 1 < columns )) && line="$line   "
      done
      printf '%s\n' "$line"
    fi
  done
  return 0
}
