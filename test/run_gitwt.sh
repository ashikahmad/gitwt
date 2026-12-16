#!/usr/bin/env bash
# Wrapper so bats `run` can invoke gitwt and capture cd behavior.
# After gitwt runs, prints __PWD__:<cwd> so tests can assert the final directory.
# GITWT_TEST_SHELL=zsh runs gitwt in zsh instead of bash. GITWT_TEST_ZSH_SETUP is zsh code
# run before gitwt there, standing in for a user's .zshrc (a chpwd hook, say).

GITWT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${GITWT_TEST_SHELL:-}" == zsh ]]; then
  exec zsh -fc 'eval "${GITWT_TEST_ZSH_SETUP:-}"; source "$1/gitwt.sh"; shift; gitwt "$@"; s=$?; echo "__PWD__:$(pwd -P)"; exit $s' \
    zsh "$GITWT_ROOT" "$@"
fi

# shellcheck source=../gitwt.sh
source "$GITWT_ROOT/gitwt.sh"

gitwt "$@"
_gitwt_exit=$?
echo "__PWD__:$(pwd -P)"
exit $_gitwt_exit
