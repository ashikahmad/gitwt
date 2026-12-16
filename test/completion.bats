#!/usr/bin/env bats
# docs/behaviour.md, "Zsh tab-completion" (CMP-*). Runs _gitwt's helpers in zsh with compsys's
# functions stubbed to print what would be offered, one per line.

load 'test_helper'

setup() {
  command -v zsh >/dev/null || skip "zsh isn't installed"
  setup_repo
  git init -q --bare -b main "$TEST_WORK_DIR/origin.git"
  git remote add origin "$TEST_WORK_DIR/origin.git"
  git push -q -u origin main
  local b
  for b in feature/a feature/b fix/c; do git push -q origin "main:$b"; done
  git fetch -q origin
  git branch localonly
  git branch feature/a origin/feature/a
  git worktree add -q -b wtb "$TEST_WORK_DIR/worktrees/myrepo/wtb" HEAD
  git tag v1
}
teardown() { teardown_repo; }

# complete <helper call> <words...> <prefix>: what the helper offers, sorted
complete() {
  local call="$1" prefix="$2"
  shift 2
  zsh -f -c '
    compadd() {
      local -a out
      while (( $# )); do
        case "$1" in
          --) shift; out+=("$@"); break ;;
          -a) out+=("${(@P)2}"); shift 2 ;;
          -S|-J|-X|-P) shift 2 ;;
          -*) shift ;;
          *) out+=("$@"); break ;;
        esac
      done
      print -rl -- "${out[@]}"
    }
    _multi_parts() { print -rl -- "${(@P)2}" }
    _files() { print -r -- "<folders>" }
    source "$1"; PREFIX="$2"; words=("${@:4}"); CURRENT=${#words}
    eval "$3"
  ' zsh "$BATS_TEST_DIRNAME/../_gitwt" "$prefix" "$call" "$@" | sort
}

@test "CMP-1: commands include the aliases" {
  run grep -E "^ +'(sw|rm|mv|ls):" "$BATS_TEST_DIRNAME/../_gitwt"
  assert_equal "${#lines[@]}" 4
}

@test "CMP-2: new offers local branches without a worktree, flags and <remote>/" {
  run complete _gitwt_complete_new "" gitwt new ""
  assert_output "$(printf '%s\n' --fetch --from feature/a localonly origin/)"
}

@test "CMP-3: new origin/ offers origin's branches you don't have locally" {
  run complete _gitwt_complete_new origin/ gitwt new origin/
  assert_output "$(printf '%s\n' origin/feature/b origin/fix/c)"
}

@test "CMP-4: --from offers local branches and <remote>/, never tags" {
  run complete _gitwt_complete_new "" gitwt new x --from ""
  assert_output "$(printf '%s\n' feature/a localonly main origin/ wtb)"
  run complete _gitwt_complete_new origin/ gitwt new x --from origin/
  assert_output "$(printf '%s\n' origin/feature/a origin/feature/b origin/fix/c origin/main)"
}

@test "CMP-2: no bare remote branch names" {
  run complete _gitwt_complete_new fix gitwt new fix
  refute_output --partial "fix/c"
}

@test "CMP-5: switch offers branches with a worktree, the main repo's included" {
  run complete "_gitwt_complete_target 0" "" gitwt sw ""
  assert_output "$(printf '%s\n' main wtb)"
}

@test "CMP-6 / CMP-7: remove and move leave out the main repo's branch" {
  run complete "_gitwt_complete_target 1" "" gitwt rm ""
  assert_output "wtb"
}

@test "CMP-9: a path-like word gets worktree folders" {
  run complete "_gitwt_complete_target 1" / gitwt rm /
  assert_output "$TEST_WORK_DIR/worktrees/myrepo/wtb"
  run complete "_gitwt_complete_target 1" ./ gitwt rm ./
  assert_output "<folders>"
}

@test "CMP-9: switch gets worktree folders too, the main repo's included" {
  run complete "_gitwt_complete_target 0" / gitwt sw /
  assert_output "$(printf '%s\n' "$TEST_REPO" "$TEST_WORK_DIR/worktrees/myrepo/wtb")"
}

@test "CMP-9: a word starting with ~ gets folders with ~ for your home folder, as list shows them" {
  HOME="$TEST_WORK_DIR" run complete "_gitwt_complete_target 0" "~" gitwt sw "~"
  assert_output "$(printf '%s\n' "~/myrepo" "~/worktrees/myrepo/wtb")"
  # A trailing slash on HOME changes nothing
  HOME="$TEST_WORK_DIR/" run complete "_gitwt_complete_target 1" "~" gitwt rm "~"
  assert_output "~/worktrees/myrepo/wtb"
  # A folder whose name only starts with the home folder's name keeps its full path
  HOME="$TEST_WORK_DIR/work" run complete "_gitwt_complete_target 1" "~" gitwt rm "~"
  assert_output "$TEST_WORK_DIR/worktrees/myrepo/wtb"
}

@test "CMP-9: folders are quoted for the command line, so a space or \$( ) stays in the name" {
  git worktree add -q -b spa "$TEST_WORK_DIR/worktrees/myrepo/sp ace" HEAD
  git worktree add -q -b inj "$TEST_WORK_DIR/worktrees/myrepo/inj\$(id)" HEAD
  run complete "_gitwt_complete_target 1" / gitwt remove /
  assert_line "$TEST_WORK_DIR/worktrees/myrepo/sp\\ ace"
  assert_line "$TEST_WORK_DIR/worktrees/myrepo/inj\\\$\\(id\\)"
  # After ~, only the part after ~/ is quoted, so the shell still expands ~
  HOME="$TEST_WORK_DIR" run complete "_gitwt_complete_target 1" "~" gitwt remove "~"
  assert_line "~/worktrees/myrepo/sp\\ ace"
  assert_line "~/worktrees/myrepo/inj\\\$\\(id\\)"
}

@test "CMP-9: switch never offers a bare main repo's folder" {
  git init -q --bare "$TEST_WORK_DIR/proj.git"
  git -C "$TEST_WORK_DIR/proj.git" worktree add -q -b trunk "$TEST_WORK_DIR/trunk"
  cd "$TEST_WORK_DIR/trunk"
  run complete "_gitwt_complete_target 0" / gitwt sw /
  assert_output "$TEST_WORK_DIR/trunk"
}

@test "CMP-2: once the branch is written, new offers only the flags not used yet" {
  run complete _gitwt_complete_new "" gitwt new x ""
  assert_output "$(printf '%s\n' --fetch --from)"
  run complete _gitwt_complete_new "" gitwt new x --from main ""
  assert_output "--fetch"
  run complete _gitwt_complete_new "" gitwt new --fetch ""
  assert_output "$(printf '%s\n' --from feature/a localonly origin/)"
  run complete _gitwt_complete_new "" gitwt new --from=main ""
  assert_output "$(printf '%s\n' --fetch feature/a localonly origin/)"
  run complete _gitwt_complete_new "" gitwt new --from main x ""
  assert_output "--fetch"
}

@test "CMP-4: --from= offers the same as --from" {
  run complete _gitwt_complete_new --from= gitwt new x --from=
  assert_output "$(printf '%s\n' feature/a localonly main origin/ wtb)"
}

@test "CMP-10: help offers the commands" {
  run complete _gitwt_complete_help "" gitwt help ""
  assert_output "$(printf '%s\n' help list move new remove switch version)"
}

