#!/usr/bin/env bats

# The agent skill (skills/gitwt/SKILL.md), its Claude Code plugin files (.claude-plugin/),
# and the Claude Code hooks in the guide's "Using gitwt with AI agents" section.

load 'test_helper'
bats_require_minimum_version 1.5.0

ROOT="$BATS_TEST_DIRNAME/.."
SKILL="$ROOT/skills/gitwt/SKILL.md"

# Prints <file>'s frontmatter (between the first two --- lines).
frontmatter() { awk 'NR == 1 && $0 != "---" { exit 1 } NR > 1 && $0 == "---" { exit } NR > 1' "$1"; }

# Prints <key> from <json file>, read with jq or python3.
json_get() {
  if command -v jq >/dev/null; then jq -r "$2" "$1"
  else python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].lstrip(".").replace("[", ".").replace("]", "").split("."):
    d = d[int(k)] if k.isdigit() else d[k]
print(d)' "$1" "$2"
  fi
}

@test "skill: frontmatter follows the Agent Skills format" {
  local fm name desc
  fm="$(frontmatter "$SKILL")"
  name="$(sed -n 's/^name: //p' <<<"$fm")"
  desc="$(sed -n 's/^description: //p' <<<"$fm")"
  # The name matches its folder: lowercase letters, digits and hyphens, at most 64
  assert_equal "$name" "gitwt"
  # 1 to 1024 characters
  (( ${#desc} > 0 && ${#desc} <= 1024 )) || fail "description is ${#desc} characters"
  # Only the fields every agent reads; Claude Code-only ones break some others
  run grep -vE '^(name|description|license|compatibility|metadata|allowed-tools):' <<<"$fm"
  assert_output ""
}

@test "skill: stays short: under 500 lines, as Claude Code advises" {
  (( $(wc -l < "$SKILL") < 500 ))
}

@test "skill: every guide link names a page the site builds from docs/usage.md" {
  command -v ruby >/dev/null || skip "ruby isn't installed"
  local pages link n=0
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
    link="${link%[.,;:]}"   # the end of a sentence
    link="${link%%#*}"
    [[ $'\n'"$pages"$'\n' == *$'\n'"$link"$'\n'* ]] || fail "no such page: $link"
    n=$((n + 1))
  done < <(grep -oE 'https://ashikahmad.github.io/gitwt[^ )`]*' "$SKILL")
  (( n > 0 ))
}

@test "skill: the plugin's version matches gitwt's" {
  command -v jq >/dev/null || command -v python3 >/dev/null || skip "needs jq or python3"
  local v
  v="$(sed -n 's/^ *local GITWT_VERSION="\(.*\)"/\1/p' "$ROOT/gitwt.sh")"
  assert_equal "$(json_get "$ROOT/.claude-plugin/plugin.json" .version)" "$v"
}

@test "skill: the repo is a marketplace listing itself as the gitwt plugin" {
  command -v jq >/dev/null || command -v python3 >/dev/null || skip "needs jq or python3"
  local m="$ROOT/.claude-plugin/marketplace.json"
  assert_equal "$(json_get "$ROOT/.claude-plugin/plugin.json" .name)" "gitwt"
  assert_equal "$(json_get "$m" .name)" "gitwt"
  assert_equal "$(json_get "$m" .owner.name)" "$(json_get "$ROOT/.claude-plugin/plugin.json" .author.name)"
  assert_equal "$(json_get "$m" '.plugins[0].name')" "gitwt"
  assert_equal "$(json_get "$m" '.plugins[0].source')" "./"
}

# --- the guide's Claude Code hooks ------------------------------------------------------

# Sets HOOK_CREATE and HOOK_REMOVE to the hook commands in the guide, loading this repo's
# gitwt.sh instead of the installed one.
guide_hooks() {
  local json
  json="$(awk '/^### Claude Code.s own worktrees/ { s = 1 } s && /^```json/ { j = 1; next } j && /^```/ { exit } j' "$ROOT/docs/usage.md")"
  [[ -n "$json" ]] || fail "no hooks JSON in the guide"
  HOOK_CREATE="$(jq -r '.hooks.WorktreeCreate[0].hooks[0].command' <<<"$json")"
  HOOK_REMOVE="$(jq -r '.hooks.WorktreeRemove[0].hooks[0].command' <<<"$json")"
  HOOK_CREATE="${HOOK_CREATE//\~\/.config\/gitwt\/gitwt.sh/$ROOT/gitwt.sh}"
  HOOK_REMOVE="${HOOK_REMOVE//\~\/.config\/gitwt\/gitwt.sh/$ROOT/gitwt.sh}"
}

# Runs hook <command> as Claude Code does, with <json> as its input. Sets output (stdout
# only) and status; stderr goes to $BATS_TEST_TMPDIR/stderr.
run_hook() {
  run --separate-stderr sh -c "$1" <<<"$2"
}

@test "skill: the guide's WorktreeCreate hook prints only the new worktree's path, and WorktreeRemove removes it" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  guide_hooks
  run_hook "$HOOK_CREATE" '{"session_id":"s","cwd":"x","hook_event_name":"WorktreeCreate","name":"bright-fox"}'
  assert_success
  assert_output "$(wt bright-fox)"
  [[ "$stderr" == *"Creating new branch 'bright-fox'"* ]]
  [[ -d "$(wt bright-fox)" ]]

  # The same name again: that worktree
  run_hook "$HOOK_CREATE" '{"name":"bright-fox"}'
  assert_success
  assert_output "$(wt bright-fox)"

  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt bright-fox)\"}"
  assert_success
  assert_output ""
  [[ ! -e "$(wt bright-fox)" ]]
  run git -C "$TEST_REPO" branch --list bright-fox
  assert_output ""
  teardown_repo
}

@test "skill: the guide's hooks fail, printing no path, when gitwt refuses" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"bad..name"}'
  assert_failure
  assert_output ""

  # Uncommitted work stops the removal
  run_hook "$HOOK_CREATE" '{"name":"busy"}'
  assert_success
  echo work > "$(wt busy)/notes.txt"
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt busy)\"}"
  assert_failure
  [[ "$stderr" == *"uncommitted changes"* ]]
  [[ -f "$(wt busy)/notes.txt" ]]
  teardown_repo
}

@test "skill: the guide's hooks work from any folder, and fail on input without a name or path" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"far"}'
  assert_success
  # Claude Code may run the remove hook from a folder outside the repo
  cd "$BATS_TEST_TMPDIR"
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt far)\"}"
  assert_success
  [[ ! -e "$(wt far)" ]]
  cd "$TEST_REPO"

  run_hook "$HOOK_CREATE" '{"session_id":"s"}'
  assert_failure
  assert_output ""
  run git -C "$TEST_REPO" branch --list null
  assert_output ""
  run_hook "$HOOK_REMOVE" '{"session_id":"s"}'
  assert_failure
  teardown_repo
}

@test "skill: with the guide's hook, a failed setup script still gives Claude Code the worktree" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  mkdir .gitwt
  printf '#!/bin/sh\necho setting up; exit 3\n' > .gitwt/post-create
  chmod +x .gitwt/post-create
  git add .gitwt && git commit -qm setup
  git config gitwt.postCreateApproved "$(git hash-object --no-filters .gitwt/post-create)"
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"feature-x"}'
  assert_success
  assert_output "$(wt feature-x)"
  [[ "$stderr" == *"setting up"* && "$stderr" == *"failed"* ]]
  teardown_repo
}

@test "skill: the guide's hooks leave alone a worktree you made" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  zsh -c "source '$ROOT/gitwt.sh' && gitwt new dark-mode" >/dev/null 2>&1
  [[ -d "$(wt dark-mode)" ]]
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"dark-mode"}'
  assert_failure
  assert_output ""
  [[ "$stderr" == *"is a worktree you made"* ]]

  # Removing it (were Claude Code ever to ask) keeps the worktree and its branch
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt dark-mode)\"}"
  assert_failure
  [[ "$stderr" == *"left as is"* ]]
  [[ -d "$(wt dark-mode)" ]]
  git -C "$TEST_REPO" show-ref --verify --quiet refs/heads/dark-mode
  teardown_repo
}

@test "skill: the guide's hooks keep a branch you already had when they remove its worktree" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  git -C "$TEST_REPO" branch mine
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"mine"}'
  assert_success
  assert_output "$(wt mine)"
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt mine)\"}"
  assert_success
  [[ ! -e "$(wt mine)" ]]
  git -C "$TEST_REPO" show-ref --verify --quiet refs/heads/mine
  teardown_repo
}

# Another worktree and branch are made while the create hook runs, as by a parallel
# subagent: inserted after the hook looks at the repo and before it runs gitwt new.
racing_hook() {
  local race="git worktree add -q -b racer \"$TEST_WORK_DIR/racer\" >/dev/null 2>/dev/null; gitwt new"
  HOOK_CREATE="${HOOK_CREATE/gitwt new/$race}"
  [[ "$HOOK_CREATE" == *"-b racer"* ]] || fail "the hook has no gitwt new to race"
}

@test "skill: the guide's hooks still leave your worktree alone when another worktree is made meanwhile" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  zsh -c "source '$ROOT/gitwt.sh' && gitwt new dark-mode" >/dev/null 2>&1
  guide_hooks
  racing_hook
  run_hook "$HOOK_CREATE" '{"name":"dark-mode"}'
  assert_failure
  assert_output ""
  [[ "$stderr" == *"is a worktree you made"* ]]
  [[ -d "$TEST_WORK_DIR/racer" ]]
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt dark-mode)\"}"
  assert_failure
  [[ -d "$(wt dark-mode)" ]]
  teardown_repo
}

@test "skill: the guide's hooks keep a branch you already had when another branch is made meanwhile" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  git -C "$TEST_REPO" branch mine
  guide_hooks
  racing_hook
  run_hook "$HOOK_CREATE" '{"name":"mine"}'
  assert_success
  assert_output "$(wt mine)"
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt mine)\"}"
  assert_success
  [[ ! -e "$(wt mine)" ]]
  git -C "$TEST_REPO" show-ref --verify --quiet refs/heads/mine
  teardown_repo
}

@test "skill: the guide's hooks keep your branch when Claude Code names it in another case" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  git -C "$TEST_REPO" branch Feature
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"feature"}'
  assert_success
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$output\"}"
  assert_success
  git -C "$TEST_REPO" show-ref --verify --quiet refs/heads/Feature
  teardown_repo
}

@test "skill: the guide's hooks make the worktree again after its folder was deleted" {
  command -v jq >/dev/null && command -v zsh >/dev/null || skip "needs jq and zsh"
  setup_repo
  guide_hooks
  run_hook "$HOOK_CREATE" '{"name":"feat"}'
  assert_success
  rm -rf "$(wt feat)"
  run_hook "$HOOK_CREATE" '{"name":"feat"}'
  assert_success
  assert_output "$(wt feat)"
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt feat)\"}"
  assert_success
  [[ ! -e "$(wt feat)" ]]
  teardown_repo
}

@test "skill: the guide's hooks work with bash -c too" {
  command -v jq >/dev/null || skip "needs jq"
  bash -c '(( BASH_VERSINFO[0] >= 4 ))' || skip "needs bash 4 or newer as bash"
  setup_repo
  zsh -c "source '$ROOT/gitwt.sh' && gitwt new dark-mode" >/dev/null 2>&1 || bash -c "source '$ROOT/gitwt.sh' && gitwt new dark-mode" >/dev/null 2>&1
  guide_hooks
  HOOK_CREATE="${HOOK_CREATE/zsh -c/bash -c}"
  HOOK_REMOVE="${HOOK_REMOVE/zsh -c/bash -c}"
  [[ "$HOOK_CREATE" == "bash -c "* && "$HOOK_REMOVE" == "bash -c "* ]]
  run_hook "$HOOK_CREATE" '{"name":"bright-fox"}'
  assert_success
  assert_output "$(wt bright-fox)"
  run_hook "$HOOK_CREATE" '{"name":"bright-fox"}'
  assert_success
  assert_output "$(wt bright-fox)"
  run_hook "$HOOK_CREATE" '{"name":"dark-mode"}'
  assert_failure
  [[ "$stderr" == *"is a worktree you made"* ]]
  run_hook "$HOOK_REMOVE" "{\"worktree_path\":\"$(wt bright-fox)\"}"
  assert_success
  [[ ! -e "$(wt bright-fox)" ]]
  run git -C "$TEST_REPO" branch --list bright-fox
  assert_output ""
  teardown_repo
}
