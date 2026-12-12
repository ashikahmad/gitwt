# gitwt: argument parsing. Sourced by gitwt.sh; no git in here. Works in zsh and bash 4+.
# Usage comes from a callback gitwt.sh defines: `_gitwt_usage <command>` prints a command's
# help, and `_gitwt_usage <command> short` just its usage line.

# -----------------------------------------------------------------------------
# MARK: - parsing
# -----------------------------------------------------------------------------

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

# Fails with <message> and the command's usage, on stderr.
_gitwt_usage_error() {
  echo "Error: $2" >&2
  _gitwt_usage "$1" short >&2
  return 1
}

# -----------------------------------------------------------------------------
# MARK: - suggestions
# -----------------------------------------------------------------------------

# Prints the <candidate> closest to <word>, if there's one clear match: edit distance 1 or 2,
# with two swapped letters counting as 1, and no tie.
_gitwt_closest() {
  local word="$1"
  shift
  printf '%s\n' "$@" | awk -v typo="$word" '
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
