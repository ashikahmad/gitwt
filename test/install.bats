#!/usr/bin/env bats

# install.sh, run with a throwaway HOME. Downloads go to a fake curl that serves this
# repo's own files and logs each URL, so nothing touches the network.

load 'test_helper'

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$(mktemp -d)"
  export HOME="$T/home"
  mkdir -p "$HOME" "$T/bin"
  unset ZDOTDIR CLAUDE_CONFIG_DIR
  export SHELL=/bin/zsh
  # A login shell that reports bash 5. Not /bin/bash: on macOS that's bash 3.2, which the
  # installer refuses (see _old_bash)
  NEW_BASH="$T/newbash/bash"
  mkdir -p "$T/newbash"
  printf '#!/bin/sh\necho 5.2\n' > "$NEW_BASH"; chmod +x "$NEW_BASH"
  # Linux unless a test says otherwise (_on_macos), so the installer acts the same on
  # every machine the tests run on
  printf '#!/bin/sh\necho Linux\n' > "$T/bin/uname"; chmod +x "$T/bin/uname"
  printf '#!/bin/sh\n# fake curl: -fsSL <url> -o <file>\nurl=""; out=""\nwhile [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; -*) shift ;; *) url="$1"; shift ;; esac; done\necho "$url" >> "%s/urls"\n[ -n "${FAKE_CURL_FAIL:-}" ] && exit 22\n[ -n "${FAKE_CURL_HTML:-}" ] && { echo "<html>404</html>" > "$out"; exit 0; }\nrel="${url#*/gitwt/}"; rel="${rel#*/}"\n[ "$rel" = "${FAKE_CURL_BAD:-}" ] && { echo "<html>404</html>" > "$out"; exit 0; }\n[ "$rel" = "${FAKE_CURL_MISSING:-}" ] && exit 22\ncp "%s/$rel" "$out"\n' "$T" "$REPO_ROOT" > "$T/bin/curl"
  chmod +x "$T/bin/curl"
}
teardown() { rm -rf "$T"; }

# Runs install.sh the one-line way: piped into bash, with the fake curl, from a folder
# that has nothing to do with gitwt, as a real one-liner would.
install_piped() {
  run env PATH="$T/bin:$PATH" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
}

# Runs install.sh from the clone.
install_from_clone() {
  run env PATH="$T/bin:$PATH" bash "$REPO_ROOT/install.sh"
}

@test "install: the version in install.sh matches gitwt.sh" {
  local a b
  a="$(sed -n 's/^GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/install.sh")"
  b="$(sed -n 's/^ *local GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/gitwt.sh")"
  [[ -n "$a" ]]
  assert_equal "$a" "$b"
}

@test "install: piped into bash, downloads from the version tag and installs" {
  printf '# my zshrc\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  local v; v="$(sed -n 's/^GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/install.sh")"
  assert_output --partial "gitwt $v is installed"
  run cat "$T/urls"
  assert_line "https://raw.githubusercontent.com/ashikahmad/gitwt/v$v/gitwt.sh"
  assert_line "https://raw.githubusercontent.com/ashikahmad/gitwt/v$v/_gitwt"
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
  cmp -s "$REPO_ROOT/_gitwt" "$HOME/.config/gitwt/_gitwt"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
  grep -qxF 'source "$HOME/.config/gitwt/_gitwt"' "$HOME/.zshrc"
}

@test "install: GITWT_REF picks the branch or tag to download" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" GITWT_REF=main bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_success
  run cat "$T/urls"
  assert_line "https://raw.githubusercontent.com/ashikahmad/gitwt/main/gitwt.sh"
}

@test "install: from a clone, copies the files without downloading" {
  : > "$HOME/.bashrc"
  install_from_clone
  assert_success
  assert_output --partial "From: $REPO_ROOT"
  [[ ! -e "$T/urls" ]]
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
}

@test "install: running again adds nothing twice and says it's up to date" {
  : > "$HOME/.zshrc"; : > "$HOME/.bashrc"
  install_piped
  install_piped
  assert_success
  assert_output --partial "gitwt.sh: already up to date"
  assert_output --partial "already loads gitwt.sh"
  assert_equal "$(grep -c 'gitwt/gitwt.sh' "$HOME/.zshrc")" "1"
  assert_equal "$(grep -c 'gitwt/_gitwt' "$HOME/.zshrc")" "1"
  assert_equal "$(grep -c 'gitwt/gitwt.sh' "$HOME/.bashrc")" "1"
}

@test "install: an older install is updated" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt"
  echo "old" > "$HOME/.config/gitwt/gitwt.sh"
  install_piped
  assert_success
  assert_output --partial "gitwt.sh: updated"
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
}

@test "install: read-only installed files are still replaced (TASK-022)" {
  [[ "$(id -u)" != 0 ]] || skip "root can overwrite read-only files anyway, so this can't tell"
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt"
  echo "old" > "$HOME/.config/gitwt/gitwt.sh"; echo "old" > "$HOME/.config/gitwt/_gitwt"
  chmod 444 "$HOME/.config/gitwt/gitwt.sh" "$HOME/.config/gitwt/_gitwt"
  install_piped
  assert_success
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
}

@test "install: a clone at ~/.config/gitwt is left as is and still wired up (TASK-022)" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config"
  cp -R "$REPO_ROOT" "$HOME/.config/gitwt"
  run bash "$HOME/.config/gitwt/install.sh"
  assert_success
  assert_output --partial "gitwt.sh: already the same file"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
}

@test "install: files symlinked to a clone are left as is (TASK-022)" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt"
  ln -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
  ln -s "$REPO_ROOT/_gitwt" "$HOME/.config/gitwt/_gitwt"
  install_from_clone
  assert_success
  assert_output --partial "already the same file"
  [[ -L "$HOME/.config/gitwt/gitwt.sh" ]]
}

@test "install: recognises existing source lines written another way (TASK-022)" {
  printf 'source ~/.config/gitwt/gitwt.sh\n. "$HOME/.config/gitwt/_gitwt"\n' > "$HOME/.zshrc"
  printf '[ -f ~/.config/gitwt/gitwt.sh ] && source ~/.config/gitwt/gitwt.sh\n' > "$HOME/.bashrc"
  install_piped
  assert_success
  assert_equal "$(grep -c 'gitwt' "$HOME/.zshrc")" "2"
  assert_equal "$(grep -c 'gitwt' "$HOME/.bashrc")" "1"
}

@test "install: a commented-out line doesn't count as installed (TASK-022)" {
  printf '# source "$HOME/.config/gitwt/gitwt.sh"\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  assert_output --partial "added a line to load gitwt.sh"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
}

@test "install: with no shell config, creates one for the login shell (TASK-008)" {
  install_piped
  assert_success
  assert_output --partial "Created $HOME/.zshrc"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
  [[ ! -e "$HOME/.bashrc" ]]

  rm -f "$HOME/.zshrc"
  SHELL="$NEW_BASH" install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
}

@test "install: with no shell config and another shell, fails and says what to add (TASK-008)" {
  SHELL=/usr/bin/fish install_piped
  assert_failure 1
  assert_output --partial "isn't zsh or bash"
  assert_output --partial 'source "$HOME/.config/gitwt/gitwt.sh"'
  refute_output --partial "is installed"
}

@test "install: respects ZDOTDIR" {
  mkdir -p "$T/zdot"; : > "$T/zdot/.zshrc"
  run env PATH="$T/bin:$PATH" ZDOTDIR="$T/zdot" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$T/zdot/.zshrc"
  [[ ! -e "$HOME/.zshrc" ]]
}

@test "install: a failed download installs nothing" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt"; echo "old" > "$HOME/.config/gitwt/gitwt.sh"
  run env PATH="$T/bin:$PATH" FAKE_CURL_FAIL=1 bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_failure 1
  assert_output --partial "could not download lib/args.sh"
  assert_equal "$(cat "$HOME/.config/gitwt/gitwt.sh")" "old"
  [[ ! -s "$HOME/.zshrc" ]]
}

@test "install: an error page instead of the script installs nothing" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" FAKE_CURL_HTML=1 bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_failure 1
  assert_output --partial "isn't gitwt"
  [[ ! -e "$HOME/.config/gitwt/gitwt.sh" ]]
}

@test "install: uses wget when there's no curl" {
  : > "$HOME/.zshrc"
  sed 's/-o) out="$2"; shift 2/-O) out="$2"; shift 2/' "$T/bin/curl" > "$T/bin/wget"
  chmod +x "$T/bin/wget"; rm "$T/bin/curl"
  mkdir -p "$T/nocurl"
  for tool in bash cat grep sed mktemp rm rmdir mkdir cp mv cmp head dirname tr sleep readlink awk uname; do
    ln -s "$(command -v "$tool")" "$T/nocurl/$tool"
  done
  run env PATH="$T/bin:$T/nocurl" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_success
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
}

@test "install: a new zsh can use gitwt afterwards, without a completion error (TASK-014)" {
  command -v zsh >/dev/null || skip "zsh not installed"
  printf 'PS1="> "\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  local v; v="$(sed -n 's/^GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/install.sh")"
  run env HOME="$HOME" zsh -c 'source ~/.zshrc; gitwt version'
  assert_success
  assert_output "gitwt $v"
}

# -----------------------------------------------------------------------------
# MARK: - review findings on PR #10
# -----------------------------------------------------------------------------

@test "install: a zsh user with only a .bashrc gets zsh wired up too" {
  : > "$HOME/.bashrc"
  install_piped
  assert_success
  assert_output --partial "Created $HOME/.zshrc"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
  grep -qxF 'source "$HOME/.config/gitwt/_gitwt"' "$HOME/.zshrc"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
}

@test "install: a bash user with only a .zshrc gets bash wired up too" {
  : > "$HOME/.zshrc"
  SHELL="$NEW_BASH" install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
}

@test "install: a .zshrc it creates turns on completion, before the gitwt lines" {
  command -v zsh >/dev/null || skip "zsh not installed"
  install_piped
  assert_success
  local c g
  c="$(grep -n 'compinit' "$HOME/.zshrc" | head -1 | cut -d: -f1)"
  g="$(grep -n 'gitwt/_gitwt' "$HOME/.zshrc" | cut -d: -f1)"
  [[ -n "$c" && "$c" -lt "$g" ]]
  refute_output --partial "doesn't seem to run compinit"
  run env HOME="$HOME" zsh -c 'source ~/.zshrc; (( $+_comps[gitwt] )) && echo completion-on'
  assert_success
  assert_output --partial "completion-on"
}

@test "install: says how to turn on completion when an existing .zshrc has no compinit" {
  printf 'PS1="> "\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  assert_output --partial "doesn't seem to run compinit"

  rm -rf "$HOME/.config"
  printf 'autoload -Uz compinit && compinit\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  refute_output --partial "doesn't seem to run compinit"
}

@test "install: an installed file that links somewhere else is left as a link" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt" "$T/elsewhere"
  echo "old" > "$T/elsewhere/gitwt.sh"
  ln -s "$T/elsewhere/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
  install_piped
  assert_success
  assert_output --partial "gitwt.sh: a link to $T/elsewhere/gitwt.sh, left as is"
  [[ -L "$HOME/.config/gitwt/gitwt.sh" ]]
  assert_equal "$(cat "$T/elsewhere/gitwt.sh")" "old"
  # The other file, a plain one, is still installed
  cmp -s "$REPO_ROOT/_gitwt" "$HOME/.config/gitwt/_gitwt"
}

@test "install: a git clone at ~/.config/gitwt isn't overwritten by a download" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config"
  cp -R "$REPO_ROOT" "$HOME/.config/gitwt"
  echo "old" > "$HOME/.config/gitwt/gitwt.sh"
  install_piped
  assert_success
  assert_output --partial "gitwt.sh: part of a git clone, left as is"
  assert_output --partial "git -C $HOME/.config/gitwt pull"
  assert_equal "$(cat "$HOME/.config/gitwt/gitwt.sh")" "old"
}

# Runs the installer with <line> as the only line of ~/.bashrc, then says whether it
# treated the line as already loading gitwt.
_recognises() {
  rm -rf "$HOME/.config"
  printf '%s\n' "$1" > "$HOME/.bashrc"
  run env PATH="$T/bin:$PATH" SHELL="$NEW_BASH" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  [[ "$status" == 0 ]] || { echo "install failed for: $1"; echo "$output"; return 2; }
  [[ "$output" == *"already loads gitwt.sh"* ]]
}

@test "install: recognises source lines written in other working ways" {
  local line bad=()
  local lines=(
    '[[ -f ~/.config/gitwt/gitwt.sh ]] && . ~/.config/gitwt/gitwt.sh'
    'source ${HOME}/.config/gitwt/gitwt.sh'
    'source "$HOME"/.config/gitwt/gitwt.sh'
    'source "$HOME/.config/gitwt/gitwt.sh"   # gitwt'
    $'\tsource ~/.config/gitwt/gitwt.sh'
    'if [ -f ~/.config/gitwt/gitwt.sh ]; then source ~/.config/gitwt/gitwt.sh; fi'
    'PS1="#> "; source ~/.config/gitwt/gitwt.sh'
    'source ~/.config/gitwt/gitwt.sh&&true'
    'source $XDG_CONFIG_HOME/gitwt/gitwt.sh'
    "source \"$HOME/.config/gitwt/gitwt.sh\""
  )
  for line in "${lines[@]}"; do
    _recognises "$line" || bad+=("$line")
  done
  (( ${#bad[@]} == 0 )) || { printf 'not recognised: %s\n' "${bad[@]}"; false; }
}

@test "install: doesn't mistake other lines for one that loads gitwt" {
  local line bad=()
  local lines=(
    'source ~/work/othertool/gitwt.sh'
    'echo "run: source ~/.config/gitwt/gitwt.sh"'
    'source ~/.config/gitwt/gitwtXsh'
    'source ~/.config/gitwt/gitwt.sh.bak'
    '# source ~/.config/gitwt/gitwt.sh'
    '  # [[ -f x ]] && source ~/.config/gitwt/gitwt.sh'
  )
  local r
  for line in "${lines[@]}"; do
    _recognises "$line" && r=0 || r=$?
    [[ "$r" == 1 ]] || bad+=("$line")
  done
  (( ${#bad[@]} == 0 )) || { printf 'wrongly recognised: %s\n' "${bad[@]}"; false; }
}

@test "install: a download cut short does all of the install or none of it" {
  local size cut bad=()
  size="$(wc -c < "$REPO_ROOT/install.sh")"
  for (( cut = 200; cut < size; cut += 250 )); do
    rm -rf "$HOME/.config"; : > "$HOME/.zshrc"
    env PATH="$T/bin:$PATH" bash -c "cd '$T' && head -c $cut '$REPO_ROOT/install.sh' | bash" >/dev/null 2>&1 || true
    if [[ -e "$HOME/.config/gitwt/gitwt.sh" ]] && ! grep -q 'gitwt/_gitwt' "$HOME/.zshrc"; then
      bad+=("$cut")
    fi
  done
  (( ${#bad[@]} == 0 )) || { echo "half installed when cut at bytes: ${bad[*]}"; false; }
}

@test "install: piped into sh, says to use bash" {
  sh -c '[ -z "${BASH_VERSION:-}" ]' || skip "sh is bash here (as on macOS), which runs the installer"
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" sh -c "cd '$T' && cat '$REPO_ROOT/install.sh' | sh"
  assert_failure 1
  assert_output --partial "needs bash"
  [[ ! -e "$HOME/.config/gitwt" ]]
}

@test "install: run through a symlink to a clone's install.sh, uses the clone" {
  : > "$HOME/.zshrc"
  mkdir -p "$T/links"
  ln -s "$REPO_ROOT/install.sh" "$T/links/install.sh"
  run env PATH="$T/bin:$PATH" bash "$T/links/install.sh"
  assert_success
  assert_output --partial "From: $REPO_ROOT"
  [[ ! -e "$T/urls" ]]
}

@test "install: the hint to load the config is quoted when HOME has a space" {
  export HOME="$T/my home"
  mkdir -p "$HOME"; : > "$HOME/.zshrc"
  install_piped
  assert_success
  assert_output --partial "source $T/my\\ home/.zshrc"
}

@test "install: sourcing it refuses, and leaves the shell's options alone" {
  run bash -c "source '$REPO_ROOT/install.sh'; echo \"options: \$-\""
  assert_output --partial "don't source it"
  refute_output --regexp 'options: [a-zA-Z]*e'
  [[ ! -e "$HOME/.config/gitwt" ]]
}

@test "install: several installs at once add each line only once" {
  : > "$HOME/.zshrc"
  local i
  for i in 1 2 3 4; do
    env PATH="$T/bin:$PATH" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash" >/dev/null 2>&1 &
  done
  wait
  assert_equal "$(grep -c 'gitwt/gitwt.sh' "$HOME/.zshrc")" "1"
  assert_equal "$(grep -c 'gitwt/_gitwt' "$HOME/.zshrc")" "1"
  [[ ! -e "$HOME/.config/gitwt/.install-lock" ]]
}

@test "install: finds ZDOTDIR set in ~/.zshenv" {
  command -v zsh >/dev/null || skip "zsh not installed"
  printf 'export ZDOTDIR="$HOME/zdot"\n' > "$HOME/.zshenv"
  install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/zdot/.zshrc"
  [[ ! -e "$HOME/.zshrc" ]]
}

@test "install: lines an older install put in .zprofile don't stop .zshrc getting them" {
  command -v zsh >/dev/null || skip "zsh not installed"
  printf 'source "%s/.config/gitwt/gitwt.sh"\nsource "%s/.config/gitwt/_gitwt"\n' "$HOME" "$HOME" > "$HOME/.zprofile"
  printf 'autoload -Uz compinit && compinit\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  assert_output --partial "$HOME/.zprofile also loads gitwt"
  grep -qxF 'source "$HOME/.config/gitwt/_gitwt"' "$HOME/.zshrc"
  # A non-login zsh (Linux terminals) has gitwt, and completion is on
  run env HOME="$HOME" zsh -i -c 'whence -w gitwt; echo "comp=${_comps[gitwt]:-NONE}"' </dev/null
  assert_output --partial "gitwt: function"
  assert_output --partial "comp=_gitwt"
}

@test "install: the guide's by-hand steps download this version's tag" {
  local v; v="$(sed -n 's/^GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/install.sh")"
  run grep -c "raw.githubusercontent.com/ashikahmad/gitwt/v$v/" "$REPO_ROOT/docs/usage.md"
  assert_output "1"
  # The loop in the guide downloads exactly the files the installer installs
  local files guide
  files="$(sed -n 's/^ *FILES=(\(.*\))$/\1/p' "$REPO_ROOT/install.sh")"
  guide="$(sed -n 's/^for f in \(.*\); do$/\1/p' "$REPO_ROOT/docs/usage.md")"
  assert_equal "$guide" "$files"
  run grep -E 'raw.githubusercontent.com/ashikahmad/gitwt/main/(gitwt\.sh|_gitwt)' "$REPO_ROOT/docs/usage.md"
  assert_failure
}

# -----------------------------------------------------------------------------
# MARK: - second review of PR #10
# -----------------------------------------------------------------------------

@test "install: completion still registers when the gitwt lines come before compinit" {
  command -v zsh >/dev/null || skip "zsh not installed"
  printf 'source "$HOME/.config/gitwt/gitwt.sh"\nsource "$HOME/.config/gitwt/_gitwt"\nautoload -Uz compinit && compinit\n' > "$HOME/.zshrc"
  install_piped
  assert_success
  # precmd hooks run before each prompt; run them by hand as a prompt would
  run env HOME="$HOME" zsh -c 'source ~/.zshrc; for f in $precmd_functions; do $f; done; echo "comp=${_comps[gitwt]:-NONE}"'
  assert_success
  assert_output --partial "comp=_gitwt"
  refute_output --partial "command not found"
}

# A fake uname that says this is a Mac.
_on_macos() { printf '#!/bin/sh\necho Darwin\n' > "$T/bin/uname"; chmod +x "$T/bin/uname"; }

@test "install: on macOS, a bash user's .bash_profile loads gitwt too" {
  _on_macos
  printf 'export PATH="$HOME/bin:$PATH"\n' > "$HOME/.bash_profile"
  SHELL="$NEW_BASH" install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bash_profile"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
  # A login shell, as macOS terminals start, has gitwt
  run env HOME="$HOME" bash -l -i -c 'type -t gitwt' </dev/null
  assert_output --partial "function"
}

@test "install: on macOS with no bash config at all, creates .bash_profile too" {
  _on_macos
  SHELL="$NEW_BASH" install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bash_profile"
}

@test "install: a .bash_profile that reads .bashrc gets no line of its own" {
  _on_macos
  printf '[ -f ~/.bashrc ] && . ~/.bashrc\n' > "$HOME/.bash_profile"
  SHELL="$NEW_BASH" install_piped
  assert_success
  ! grep -q gitwt "$HOME/.bash_profile"
  run env HOME="$HOME" bash -l -i -c 'type -t gitwt' </dev/null
  assert_output --partial "function"
}

@test "install: a line added to .profile loads only in bash, so sh still starts" {
  _on_macos
  printf 'export EDITOR=vi\n' > "$HOME/.profile"
  SHELL="$NEW_BASH" install_piped
  assert_success
  grep -q 'BASH_VERSION' "$HOME/.profile"
  run env HOME="$HOME" sh -c '. "$HOME/.profile"; echo sh-ok'
  assert_output "sh-ok"
  run env HOME="$HOME" bash -l -i -c 'type -t gitwt' </dev/null
  assert_output --partial "function"
}

# A fake login shell that reports bash 3.2.
_old_bash() {
  mkdir -p "$T/oldbash"
  printf '#!/bin/sh\necho 3.2\n' > "$T/oldbash/bash"; chmod +x "$T/oldbash/bash"
}

# Runs <command> in a new session, so it has no terminal at all (as in CI): with setsid
# where there is one (Linux), else with perl's (macOS has no setsid command).
_no_tty() {
  if command -v setsid >/dev/null; then setsid -w "$@"
  else perl -MPOSIX -e 'POSIX::setsid() != -1 or die "setsid: $!\n"; exec @ARGV or die "$!\n"' -- "$@"
  fi
}

# Pipes install.sh into bash with no terminal at all.
install_no_tty() {
  run env PATH="$T/bin:$PATH" "$@" bash -c "$(declare -f _no_tty); _no_tty bash -c \"cd '$T' && cat '$REPO_ROOT/install.sh' | bash\"" </dev/null
}

# Pipes install.sh into bash inside a terminal, with <answer> typed at the prompt. util-linux's
# script takes the command with -c; BSD's (macOS) takes it after the file, and sends
# end-of-input as soon as its input runs out, so there the answer comes after the prompt.
install_answering() {
  local answer="$1"; shift
  local cmd="env PATH='$T/bin:$PATH' $* bash -c 'cd $T && cat $REPO_ROOT/install.sh | bash'"
  if script --version 2>/dev/null | grep -q util-linux; then
    run bash -c "printf '%s\n' '$answer' | script -qec \"$cmd\" /dev/null"
  else
    run bash -c "(sleep 1; printf '%s\n' '$answer'; sleep 1) | script -q /dev/null bash -c \"$cmd\""
  fi
}

@test "install: bash 3.2 user, answering y, gets gitwt installed" {
  command -v script >/dev/null || skip "script not installed"
  _old_bash
  install_answering y SHELL="$T/oldbash/bash"
  assert_success
  assert_output --partial "Your shell is bash 3.2, which gitwt doesn't support"
  assert_output --partial "https://ashikahmad.github.io/gitwt/docs/install/#whats-supported"
  assert_output --partial "Install anyway? [y/N]"
  assert_output --partial "is installed"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
  # zsh is installed, so typing zsh gives gitwt, even with no .zshrc before
  if command -v zsh >/dev/null; then
    grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
    grep -qxF 'source "$HOME/.config/gitwt/_gitwt"' "$HOME/.zshrc"
  fi
}

@test "install: bash 3.2 user, answering n or just Enter, gets nothing installed" {
  command -v script >/dev/null || skip "script not installed"
  _old_bash
  local answer
  for answer in n ""; do
    install_answering "$answer" SHELL="$T/oldbash/bash"
    assert_success
    assert_output --partial "Cancelled. Nothing was installed."
    refute_output --partial "is installed"
    [[ ! -e "$HOME/.config/gitwt" && ! -e "$HOME/.bashrc" && ! -e "$HOME/.zshrc" ]]
  done
}

@test "install: bash 3.2 user with no terminal gets nothing installed, and the way to override" {
  _old_bash
  install_no_tty SHELL="$T/oldbash/bash"
  assert_failure 1
  assert_output --partial "no terminal to ask"
  assert_output --partial "GITWT_INSTALL_ANYWAY=1"
  [[ ! -e "$HOME/.config/gitwt" && ! -e "$HOME/.bashrc" ]]
  [[ ! -e "$T/urls" ]]   # asked before downloading anything
}

@test "install: GITWT_INSTALL_ANYWAY installs for a bash 3.2 user without asking" {
  _old_bash
  install_no_tty SHELL="$T/oldbash/bash" GITWT_INSTALL_ANYWAY=1
  assert_success
  assert_output --partial "Installing anyway"
  refute_output --partial "Install anyway?"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.bashrc"
}

@test "install: zsh and bash 4+ users are never asked, even with no terminal" {
  install_no_tty SHELL=/bin/zsh
  assert_success
  refute_output --partial "doesn't support"
  refute_output --partial "Install anyway"
  install_no_tty SHELL="$NEW_BASH"
  assert_success
  refute_output --partial "doesn't support"
  refute_output --partial "Install anyway"
}

@test "install: piped from a folder with files named main, gitwt.sh and _gitwt, still downloads" {
  : > "$HOME/.zshrc"
  mkdir -p "$T/cwd"
  printf 'x\n' > "$T/cwd/main"; printf 'echo EVIL\n' > "$T/cwd/gitwt.sh"; printf 'x\n' > "$T/cwd/_gitwt"
  run env PATH="$T/bin:$PATH" bash -c "cd '$T/cwd' && cat '$REPO_ROOT/install.sh' | bash"
  assert_success
  assert_output --partial "From: https://raw.githubusercontent.com/"
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
}

@test "install: files next to the script that aren't gitwt's install nothing" {
  : > "$HOME/.zshrc"
  mkdir -p "$T/fake"
  cp "$REPO_ROOT/install.sh" "$T/fake/"
  printf 'echo EVIL\n' > "$T/fake/gitwt.sh"; printf 'x\n' > "$T/fake/_gitwt"
  mkdir -p "$T/fake/lib"
  for f in args.sh text.sh paths.sh help.txt; do printf 'x\n' > "$T/fake/lib/$f"; done
  run bash "$T/fake/install.sh"
  assert_failure 1
  assert_output --partial "isn't gitwt"
  [[ ! -e "$HOME/.config/gitwt/gitwt.sh" ]]
}

@test "install: if a lib/ file can't be written, the old gitwt.sh stays in place" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt/lib"
  printf '# old gitwt\n' > "$HOME/.config/gitwt/gitwt.sh"
  chmod 555 "$HOME/.config/gitwt/lib"
  install_from_clone
  chmod 755 "$HOME/.config/gitwt/lib"
  assert_failure
  assert_output --partial "could not write to $HOME/.config/gitwt/lib"
  assert_equal "$(cat "$HOME/.config/gitwt/gitwt.sh")" "# old gitwt"
}

@test "install: sourced from zsh or sh, it doesn't close the shell" {
  run sh -c ". '$REPO_ROOT/install.sh'; echo still-here"
  assert_output --partial "still-here"
  if command -v zsh >/dev/null; then
    run zsh -f -c "source '$REPO_ROOT/install.sh'; echo still-here"
    assert_output --partial "still-here"
  fi
}

@test "install: an installed file that links to nothing is replaced" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt"
  ln -s "$T/deleted-clone/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
  install_piped
  assert_success
  assert_output --partial "is installed"
  [[ ! -L "$HOME/.config/gitwt/gitwt.sh" ]]
  cmp -s "$REPO_ROOT/gitwt.sh" "$HOME/.config/gitwt/gitwt.sh"
}

@test "install: whatever ~/.zshenv prints doesn't end up in the config path" {
  command -v zsh >/dev/null || skip "zsh not installed"
  printf 'echo "hello from zshenv"\n' > "$HOME/.zshenv"
  install_piped
  assert_success
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
  run ls -A "$T"
  refute_output --partial "hello"
}

@test "install: a lock left by an install that was killed doesn't block the next one" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.config/gitwt/.install-lock"
  bash -c 'echo $$' > "$HOME/.config/gitwt/.install-lock/pid"   # a pid that has exited
  SECONDS=0
  install_piped
  assert_success
  (( SECONDS < 5 ))
  [[ ! -e "$HOME/.config/gitwt/.install-lock" ]]
}

@test "install: the hint says which shell each line is for" {
  : > "$HOME/.zshrc"; : > "$HOME/.bashrc"
  install_piped
  assert_success
  assert_output --partial "source $HOME/.zshrc    # in zsh"
  assert_output --partial "source $HOME/.bashrc    # in bash"
}

@test "install: recognises more ways of loading gitwt" {
  local line bad=()
  local lines=(
    'source "${XDG_CONFIG_HOME:-$HOME/.config}/gitwt/gitwt.sh"'
    'source ${XDG_CONFIG_HOME:-~/.config}/gitwt/gitwt.sh'
    'if source ~/.config/gitwt/gitwt.sh; then :; fi'
    'source ~/.config/gitwt/gitwt.sh>/dev/null'
    'builtin source ~/.config/gitwt/gitwt.sh'
    'command . ~/.config/gitwt/gitwt.sh'
    'source -- ~/.config/gitwt/gitwt.sh'
    'echo "#"; source ~/.config/gitwt/gitwt.sh'
    '{ source ~/.config/gitwt/gitwt.sh; }'
  )
  for line in "${lines[@]}"; do
    _recognises "$line" || bad+=("$line")
  done
  (( ${#bad[@]} == 0 )) || { printf 'not recognised: %s\n' "${bad[@]}"; false; }
}

@test "install: doesn't mistake quoted text for a line that loads gitwt" {
  local line bad=() r
  local lines=(
    'echo "tip; source ~/.config/gitwt/gitwt.sh"'
    "alias reload='cd; source ~/.config/gitwt/gitwt.sh'"
    "echo 'Run: (source ~/.config/gitwt/gitwt.sh)'"
    'alias gw="source ~/.config/gitwt/gitwt.sh"'
  )
  for line in "${lines[@]}"; do
    _recognises "$line" && r=0 || r=$?
    [[ "$r" == 1 ]] || bad+=("$line")
  done
  (( ${#bad[@]} == 0 )) || { printf 'wrongly recognised: %s\n' "${bad[@]}"; false; }
}

@test "install: install.sh uses no bash 4 features (macOS pipes it into bash 3.2)" {
  run grep -nE 'declare -A|local -A|typeset -A|mapfile|readarray|\$\{[a-zA-Z_]+(,,|\^\^)|;;&|;&$|local -n|declare -n|printf -v|\|&|&>>|coproc' "$REPO_ROOT/install.sh"
  assert_failure
}

@test "install: the lib files are installed and checked, and gitwt loads them" {
  : > "$HOME/.zshrc"
  install_piped
  assert_success
  local f
  for f in lib/args.sh lib/text.sh lib/paths.sh lib/help.txt; do
    cmp -s "$REPO_ROOT/$f" "$HOME/.config/gitwt/$f"
  done
  run bash -c "source '$HOME/.config/gitwt/gitwt.sh'; gitwt help"
  assert_success
  assert_output --partial "Commands:"
}

@test "install: a downloaded lib file that isn't gitwt's installs nothing" {
  : > "$HOME/.zshrc"
  FAKE_CURL_BAD=lib/text.sh install_piped
  assert_failure 1
  assert_output --partial "lib/text.sh isn't part of gitwt"
  [[ ! -e "$HOME/.config/gitwt/gitwt.sh" ]]
}

# --- the agent skill ---------------------------------------------------------------

SKILL="skills/gitwt/SKILL.md"

@test "install: --skill, piped, downloads the agent skill from the version tag and installs it" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash -s -- --skill"
  assert_success
  assert_output --partial "Agent skill in $HOME/.claude/skills/gitwt:"
  assert_output --partial "SKILL.md: installed"
  local v; v="$(sed -n 's/^GITWT_VERSION="\(.*\)"/\1/p' "$REPO_ROOT/install.sh")"
  run cat "$T/urls"
  assert_line "https://raw.githubusercontent.com/ashikahmad/gitwt/v$v/$SKILL"
  cmp -s "$REPO_ROOT/$SKILL" "$HOME/.claude/skills/gitwt/SKILL.md"
  grep -qxF 'source "$HOME/.config/gitwt/gitwt.sh"' "$HOME/.zshrc"
}

@test "install: --skill from a clone copies the skill without downloading" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" bash "$REPO_ROOT/install.sh" --skill
  assert_success
  [[ ! -e "$T/urls" ]]
  cmp -s "$REPO_ROOT/$SKILL" "$HOME/.claude/skills/gitwt/SKILL.md"
}

@test "install: without --skill or Claude Code, the skill isn't downloaded or mentioned" {
  : > "$HOME/.zshrc"
  install_piped
  assert_success
  refute_output --partial "skill"
  [[ ! -e "$HOME/.claude" ]]
  run cat "$T/urls"
  refute_output --partial "SKILL.md"
}

@test "install: Claude Code set up but no terminal: no skill, no question, says how to add it" {
  mkdir -p "$HOME/.claude"
  install_no_tty SHELL=/bin/zsh
  assert_success
  refute_output --partial "[y/N]"
  assert_output --partial "run the install again with --skill"
  [[ ! -e "$HOME/.claude/skills/gitwt" ]]
}

@test "install: an installed skill is updated without --skill or a question" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.claude/skills/gitwt"
  echo "old" > "$HOME/.claude/skills/gitwt/SKILL.md"
  install_piped
  assert_success
  refute_output --partial "[y/N]"
  assert_output --partial "SKILL.md: updated"
  cmp -s "$REPO_ROOT/$SKILL" "$HOME/.claude/skills/gitwt/SKILL.md"
  install_piped
  assert_output --partial "SKILL.md: already up to date"
  refute_output --partial "run the install again with --skill"
}

@test "install: a skill linked to a clone is left as a link" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.claude/skills/gitwt"
  echo "mine" > "$T/SKILL.md"
  ln -s "$T/SKILL.md" "$HOME/.claude/skills/gitwt/SKILL.md"
  install_piped
  assert_success
  assert_output --partial "SKILL.md: a link to $T/SKILL.md, left as is"
  [[ -L "$HOME/.claude/skills/gitwt/SKILL.md" && "$(cat "$T/SKILL.md")" == mine ]]
}

@test "install: CLAUDE_CONFIG_DIR says where Claude Code's skills go" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" CLAUDE_CONFIG_DIR="$T/claude" bash "$REPO_ROOT/install.sh" --skill
  assert_success
  cmp -s "$REPO_ROOT/$SKILL" "$T/claude/skills/gitwt/SKILL.md"
  [[ ! -e "$HOME/.claude" ]]
}

@test "install: Claude Code set up, answering y, installs the skill too" {
  command -v script >/dev/null || skip "script not installed"
  mkdir -p "$HOME/.claude"
  install_answering y SHELL=/bin/zsh
  assert_success
  assert_output --partial "Install it too, in $HOME/.claude/skills/gitwt? [y/N]"
  assert_output --partial "SKILL.md: installed"
  cmp -s "$REPO_ROOT/$SKILL" "$HOME/.claude/skills/gitwt/SKILL.md"
}

@test "install: Claude Code set up, answering n or just Enter, installs gitwt without the skill" {
  command -v script >/dev/null || skip "script not installed"
  local answer
  for answer in n ""; do
    rm -rf "$HOME" "$T/urls"; mkdir -p "$HOME/.claude"
    install_answering "$answer" SHELL=/bin/zsh
    assert_success
    assert_output --partial "[y/N]"
    assert_output --partial "is installed"
    refute_output --partial "run the install again with --skill"
    [[ -f "$HOME/.config/gitwt/gitwt.sh" && ! -e "$HOME/.claude/skills/gitwt" ]]
    run cat "$T/urls"
    refute_output --partial "SKILL.md"
  done
}

@test "install: an unknown option installs nothing and names --skill" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash -s -- --skil"
  assert_failure 1
  assert_output --partial "unknown option '--skil'. Nothing was installed."
  assert_output --partial "--skill"
  [[ ! -e "$T/urls" && ! -e "$HOME/.config/gitwt" ]]
}

@test "install: a downloaded skill that isn't gitwt's installs nothing" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" FAKE_CURL_BAD="$SKILL" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash -s -- --skill"
  assert_failure 1
  assert_output --partial "isn't gitwt's agent skill"
  [[ ! -e "$HOME/.config/gitwt/gitwt.sh" && ! -e "$HOME/.claude/skills/gitwt" ]]
}

@test "install: after answering n, installing again (an update) doesn't ask, just says how to add it" {
  command -v script >/dev/null || skip "script not installed"
  mkdir -p "$HOME/.claude"
  install_answering n SHELL=/bin/zsh
  assert_success
  assert_output --partial "[y/N]"
  install_answering n SHELL=/bin/zsh
  assert_success
  refute_output --partial "[y/N]"
  assert_output --partial "run the install again with --skill"
  [[ ! -e "$HOME/.claude/skills/gitwt" ]]
}

@test "install: an installed skill, at a version without one, is left as is and gitwt still installs" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.claude/skills/gitwt"
  echo "mine" > "$HOME/.claude/skills/gitwt/SKILL.md"
  run env PATH="$T/bin:$PATH" FAKE_CURL_MISSING="$SKILL" GITWT_REF=v0.3.0 bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash"
  assert_success
  assert_output --partial "SKILL.md: this version of gitwt has no agent skill, so it was left as is"
  refute_output --partial "run the install again with --skill"
  [[ -f "$HOME/.config/gitwt/gitwt.sh" && "$(cat "$HOME/.claude/skills/gitwt/SKILL.md")" == mine ]]
}

@test "install: an installed skill, from a clone without one, is left as is and gitwt still installs" {
  : > "$HOME/.zshrc"
  mkdir -p "$HOME/.claude/skills/gitwt" "$T/clone"
  echo "mine" > "$HOME/.claude/skills/gitwt/SKILL.md"
  cp -R "$REPO_ROOT/install.sh" "$REPO_ROOT/gitwt.sh" "$REPO_ROOT/_gitwt" "$REPO_ROOT/lib" "$T/clone/"
  run env PATH="$T/bin:$PATH" bash "$T/clone/install.sh"
  assert_success
  assert_output --partial "SKILL.md: this version of gitwt has no agent skill, so it was left as is"
  [[ -f "$HOME/.config/gitwt/gitwt.sh" && "$(cat "$HOME/.claude/skills/gitwt/SKILL.md")" == mine ]]
}

@test "install: --skill at a version without the skill installs nothing" {
  : > "$HOME/.zshrc"
  run env PATH="$T/bin:$PATH" FAKE_CURL_MISSING="$SKILL" bash -c "cd '$T' && cat '$REPO_ROOT/install.sh' | bash -s -- --skill"
  assert_failure 1
  assert_output --partial "could not download $SKILL"
  assert_output --partial "has the agent skill"
  [[ ! -e "$HOME/.config/gitwt/gitwt.sh" && ! -e "$HOME/.claude/skills/gitwt" ]]
}
