GITWT_RUNNER="$BATS_TEST_DIRNAME/run_gitwt.sh"

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

setup_repo() {
  local _tmpdir
  _tmpdir="$(mktemp -d -t gitwt-test-XXXXX)"
  TEST_WORK_DIR="$(cd "$_tmpdir" && pwd -P)"
  # Keep the developer's own git config (e.g. gitwt.path) out of the tests
  export HOME="$TEST_WORK_DIR/home"
  mkdir "$HOME"
  unset XDG_CONFIG_HOME
  export GIT_CONFIG_NOSYSTEM=1
  TEST_REPO="$TEST_WORK_DIR/myrepo"
  mkdir "$TEST_REPO"
  git -C "$TEST_REPO" init -b main
  git -C "$TEST_REPO" config user.email "test@test.com"
  git -C "$TEST_REPO" config user.name "Test"
  touch "$TEST_REPO/README.md"
  git -C "$TEST_REPO" add README.md
  git -C "$TEST_REPO" commit -m "init"
  cd "$TEST_REPO" || return 1
}

# Prints where the default gitwt.path puts the worktree folder <slug>.
wt() { printf '%s\n' "$TEST_WORK_DIR/worktrees/myrepo/$1"; }

teardown_repo() {
  cd /tmp || true
  rm -rf "$TEST_WORK_DIR"
}
