#!/usr/bin/env bats
# lib/args.sh: _gitwt_parse_args and _gitwt_closest

load 'lib_helper'

# Parses <args> for a command taking at most <max> arguments and --from=, --fetch, -l|--long,
# then prints the result as "pos=<a>,<b> from=<v> fetch=<v> long=<v> rc=<status>".
parse() {
  local max="$1" args="$2"
  lib_run args "
    _gitwt_usage() { echo \"usage of \$1\"; }
    local_test() {
      local -a pos; local -A opts; pos=()
      _gitwt_parse_args cmd $max --from= --fetch '-l|--long' -- $args
      local rc=\$? p joined=''
      for p in \"\${pos[@]}\"; do joined=\"\${joined:+\$joined,}\$p\"; done
      echo \"pos=\$joined from=\${opts[from]:-} fetch=\${opts[fetch]:-} long=\${opts[long]:-} rc=\$rc\"
    }
    local_test"
}

@test "args: flags and their values, in any order" {
  parse 2 "a --from b --fetch c"
  assert_output --partial "pos=a,c from=b fetch=1 long= rc=0"
  parse 1 "--from=b -l a"
  assert_output --partial "pos=a from=b fetch= long=1 rc=0"
  parse 1 "--long a"
  assert_output --partial "long=1 rc=0"
}

@test "args: everything after -- is an argument" {
  parse 2 "-- --fetch -h"
  assert_output --partial "pos=--fetch,-h from= fetch= long= rc=0"
}

@test "args: -h and --help print the usage and return 2" {
  parse 1 "a -h"
  assert_output --partial "usage of cmd"
  assert_output --partial "rc=2"
}

@test "args: errors print the reason and the usage, and return 1" {
  parse 1 "--frm"
  assert_output --partial "Error: unknown option '--frm'."
  assert_output --partial "usage of cmd"
  assert_output --partial "rc=1"
  parse 1 "a b"
  assert_output --partial "too many arguments"
  parse 1 "--from"
  assert_output --partial "--from needs a value"
  parse 1 "--from= x"
  assert_output --partial "--from needs a value"
  parse 1 "--fetch=1"
  assert_output --partial "--fetch doesn't take a value"
  parse 1 "--from a --from b"
  assert_output --partial "--from was given twice, as 'a' and 'b'"
}

@test "args: the same flag twice with the same value is fine" {
  parse 1 "--from a --from a --fetch --fetch"
  assert_output --partial "from=a fetch=1 long= rc=0"
}

@test "closest: one clear match within 2 edits, swapped letters counting as 1" {
  lib_run args '_gitwt_closest nwe new switch remove; echo "|"; _gitwt_closest swich new switch; echo "|"; _gitwt_closest zzzzzz new switch; echo "|"; _gitwt_closest ab ac ad'
  assert_output "$(printf '%s\n' new '|' switch '|' '|')"
}
