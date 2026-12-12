#!/usr/bin/env bats
# lib/text.sh: quoting, padding and tables

load 'lib_helper'

@test "shq: quotes only when needed" {
  lib_run text "_gitwt_shq feature/x-1; echo; _gitwt_shq 'a b'; echo; _gitwt_shq \"it's\""
  assert_line --index 0 "feature/x-1"
  assert_line --index 1 "'a b'"
  assert_line --index 2 "'it'\\''s'"
}

@test "pad: counts characters, not bytes, in a UTF-8 locale" {
  LC_ALL=en_US.UTF-8 lib_run text '_gitwt_pad "✓ ok" 6; printf "[%s]\n" "$padded"; _gitwt_pad toolong 3; printf "[%s]\n" "$padded"'
  assert_line --index 0 "[✓ ok  ]"
  assert_line --index 1 "[toolong]"
}

@test "rule: <chars> repeated and cut to the width; nothing without chars" {
  LC_ALL=en_US.UTF-8 lib_run text '_gitwt_rule 4 -; printf "[%s]\n" "$rule"; _gitwt_rule 5 "-="; printf "[%s]\n" "$rule"; _gitwt_rule 3 ─; printf "[%s]\n" "$rule"; _gitwt_rule 4 ""; printf "[%s]\n" "$rule"'
  assert_output "$(printf '%s\n' '[----]' '[-=-=-]' '[───]' '[]')"
}

@test "table: cells fill rows; columns as wide as their widest cell, 3 spaces apart" {
  LC_ALL=en_US.UTF-8 lib_run text '_gitwt_table 3 a "✓ clean" x  longer - y'
  assert_output "$(printf '%s\n' 'a        ✓ clean   x' 'longer   -         y')"
}

@test "table: --underline underlines each non-empty header cell with its chars" {
  lib_run text '_gitwt_table --underline = 3 NAME "" PATH  main x repo  feature/long yy wt/x'
  assert_output "$(printf '%s\n' \
    'NAME                PATH' \
    '============        ====' \
    'main           x    repo' \
    'feature/long   yy   wt/x')"
}

@test "table: --header alone gives a header with no underline; no flag, no header" {
  lib_run text '_gitwt_table --header 2 A B  1 2; echo "|"; _gitwt_table 2 A B  1 2'
  assert_output "$(printf '%s\n' 'A   B' '1   2' '|' 'A   B' '1   2')"
}

@test "table: -1 joins the marker column with one space" {
  lib_run text '_gitwt_table -1 --underline - 3 "" BRANCH PATH  "*" main repo  "" feat wt/feat'
  assert_output "$(printf '%s\n' \
    '  BRANCH   PATH' \
    '  ------   -------' \
    '* main     repo' \
    '  feat     wt/feat')"
}

@test "table: an empty last cell leaves no trailing spaces; a filled one gets its column" {
  lib_run text '_gitwt_table --underline - 3 A B ""  1 22 ""  333 4 "(locked)"'
  assert_line --index 0 "A     B"
  assert_line --index 1 "---   --"
  assert_line --index 2 "1     22"
  assert_line --index 3 "333   4    (locked)"
}
