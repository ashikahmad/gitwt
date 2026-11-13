# gitwt: quoting, padding and tables. Sourced by gitwt.sh; no git in here. Works in zsh
# and bash 4+.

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

# Sets the caller's `rule` to <chars> repeated and cut to <width> characters; empty when
# <chars> is.
_gitwt_rule() {
  rule=""
  [[ -n "${2:-}" ]] || return 0
  while (( ${#rule} < $1 )); do rule="$rule$2"; done
  rule="${rule:0:$1}"
}

# Prints a table: _gitwt_table [-1] [--header] [--underline <chars>] <columns> <cell>...
# The cells fill it row by row, <columns> to a row. Each column is padded to its widest cell
# (counted in characters) and joined to the next by 3 spaces; with -1, the first column is
# joined by 1 space instead, for a marker column such as *. Trailing spaces are dropped, so
# an empty last cell leaves nothing behind.
# --header makes the first row the header. --underline <chars> (which implies --header)
# underlines each non-empty header cell with <chars> repeated to its column's width; with
# just --header there's no underline.
_gitwt_table() {
  local first_gap="   " header=0 underline=""
  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      -1)          first_gap=" " ;;
      --header)    header=1 ;;
      --underline) header=1 underline="$2"; shift ;;
    esac
    shift
  done
  local columns="$1" cell k=0 n=0 w gap line="" under="" padded rule
  shift
  local -A width
  for cell in "$@"; do
    (( ${#cell} > ${width[$k]:-0} )) && width[$k]=${#cell}
    k=$(( (k + 1) % columns ))
  done

  k=0
  for cell in "$@"; do
    w="${width[$k]:-0}" gap="   "
    (( k == 0 )) && gap="$first_gap"
    rule=""
    (( header && n < columns )) && [[ -n "$cell" ]] && _gitwt_rule "$w" "$underline"
    if (( k + 1 < columns )); then
      _gitwt_pad "$cell" "$w"; line="$line$padded$gap"
      _gitwt_pad "$rule" "$w"; under="$under$padded$gap"
    else
      line="$line$cell"
      printf '%s\n' "${line%"${line##*[! ]}"}"
      if (( header && n < columns )) && [[ -n "$underline" ]]; then
        under="$under$rule"
        printf '%s\n' "${under%"${under##*[! ]}"}"
      fi
      line="" under=""
    fi
    k=$(( (k + 1) % columns )) n=$((n + 1))
  done
  return 0
}
