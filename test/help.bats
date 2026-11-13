#!/usr/bin/env bats
# lib/help.txt: one source for `gitwt help` and `gitwt <command> --help`

load 'test_helper'

ROOT="$BATS_TEST_DIRNAME/.."

# The commands and aliases gitwt() dispatches, e.g. "new", "switch sw"
dispatched() {
  sed -n '/^gitwt() {/,/^}/p' "$ROOT/gitwt.sh" \
    | sed -n 's/^ *\([a-z][a-z|-]*\)) *_gitwt_.*/\1/p' | tr '|' ' ' \
    | sed 's/ -[-a-z]*//g'
}

# The @command lines of help.txt, e.g. "new", "switch sw"
blocks() { sed -n 's/^@command //p' "$ROOT/lib/help.txt"; }

@test "help: every command and alias gitwt runs has a help block, and nothing else does" {
  assert_equal "$(dispatched)" "$(blocks)"
}

@test "help: every command's --help is its block, and help lists its summary" {
  local line name summary
  run "$GITWT_RUNNER" help
  local all="$output"
  while read -r line; do
    name="${line%% *}"
    run "$GITWT_RUNNER" "$name" --help
    assert_success
    summary="${lines[0]}"
    assert_output --partial "Usage: gitwt $name"
    assert_output --partial "More: https://"
    [[ "$all" == *"$summary"* ]] || fail "gitwt help doesn't list: $summary"
  done < <(blocks)
}

@test "help: an alias's --help is its command's" {
  run "$GITWT_RUNNER" sw --help
  local via_alias="$output"
  run "$GITWT_RUNNER" switch --help
  assert_equal "$output" "$via_alias"
}

@test "help: a usage error prints only the usage line and where to read more" {
  run "$GITWT_RUNNER" move a b c
  assert_failure 1
  assert_line --index 0 "Error: too many arguments."
  assert_line --index 1 "Usage: gitwt move <branch or path> [<new path>]      (alias: mv)"
  assert_line --index 2 "For more: gitwt move --help"
}

@test "help: every link names a page the site builds from docs/usage.md" {
  command -v ruby >/dev/null || skip "ruby isn't installed"
  local pages link
  # The same rule as site/split_guide.rb: ## headings are pages, ### under Commands too
  pages="$(ruby -E UTF-8 -e '
    id = ->(t) { t.downcase.gsub(/[^\p{Word}\- \t]/u, "").tr(" \t", "-") }
    top = nil
    puts "/docs/"
    File.foreach(ARGV[0]) do |l|
      if l =~ /\A## +(.*?)\s*\z/ then top = $1; puts "/docs/#{id.($1)}/"
      elsif l =~ /\A### +(.*?)\s*\z/ && top == "Commands" then puts "/docs/commands/#{id.($1)}/"
      end
    end' "$ROOT/docs/usage.md")"
  while read -r link; do
    link="${link#https://ashikahmad.github.io/gitwt}"
    [[ $'\n'"$pages"$'\n' == *$'\n'"$link"$'\n'* ]] || fail "no such page: $link"
  done < <(grep -o 'https://ashikahmad.github.io/gitwt[^ ]*' "$ROOT/lib/help.txt")
}

@test "help: without help.txt, help says so instead of failing silently" {
  local copy="$BATS_TEST_TMPDIR/copy"
  mkdir -p "$copy/lib"
  cp "$ROOT/gitwt.sh" "$copy/"; cp "$ROOT"/lib/*.sh "$copy/lib/"
  run bash -c "source '$copy/gitwt.sh'; gitwt help"
  assert_failure 1
  assert_output --partial "help.txt is missing"
}
