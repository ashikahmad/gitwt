# For unit tests of lib/*.sh: `lib_run <lib> <code>` sources lib/<lib>.sh alone and runs
# <code>, in bash, or in zsh with GITWT_TEST_SHELL=zsh.
load 'libs/bats-support/load'
load 'libs/bats-assert/load'

lib_run() {
  local lib="$1" code="$2" root
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  if [[ "${GITWT_TEST_SHELL:-}" == zsh ]]; then
    run zsh -f -c "_GITWT_US=\$'\\037'; source '$root/lib/$lib.sh'; $code"
  else
    run bash -c "_GITWT_US=\$'\\037'; source '$root/lib/$lib.sh'; $code"
  fi
}
