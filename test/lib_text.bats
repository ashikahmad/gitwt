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

@test "rule: a ─ line of the given width" {
  LC_ALL=en_US.UTF-8 lib_run text '_gitwt_rule 4; printf "[%s]\n" "$rule"; _gitwt_rule 0; printf "[%s]\n" "$rule"'
  assert_line --index 0 "[────]"
  assert_line --index 1 "[]"
}

@test "table: columns as wide as their widest cell, with a rule under the header" {
  LC_ALL=en_US.UTF-8 lib_run text '
    us="$_GITWT_US"
    _gitwt_table 3 "  ${us}NAME${us}SYNC${us}PATH" "* ${us}main${us}✓ clean${us}repo" "  ${us}feature/long${us}-${us}wt/x${us}   (locked)"'
  assert_line --index 0 "  NAME           SYNC      PATH"
  assert_line --index 1 "  ────────────   ───────   ────"
  assert_line --index 2 "* main           ✓ clean   repo"
  assert_line --index 3 "  feature/long   -         wt/x   (locked)"
}

@test "table: empty cells keep their columns" {
  lib_run text '
    us="$_GITWT_US"
    _gitwt_table 2 "${us}A${us}B" "${us}${us}x"'
  assert_line --index 0 "A   B"
  assert_line --index 2 "    x"
}
