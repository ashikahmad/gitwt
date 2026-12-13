#!/usr/bin/env bats
# lib/paths.sh: reading paths, folders and files

load 'lib_helper'

setup() {
  TMP="$(cd "$(mktemp -d -t gitwt-paths-XXXXX)" && pwd -P)"
}
teardown() { rm -rf "$TMP"; }

@test "is_path: . .. and anything starting with / ./ ../ ~ is a path" {
  lib_run paths 'for a in . .. /x ./x ../x "~" "~/x" x feature/x "~x" .x; do _gitwt_is_path "$a" && echo "$a: path" || echo "$a: name"; done'
  assert_output "$(printf '%s\n' '.: path' '..: path' '/x: path' './x: path' '../x: path' '~: path' '~/x: path' 'x: name' 'feature/x: name' '~x: name' '.x: name')"
}

@test "normalize_path: resolves . .. and repeated slashes without touching the disk" {
  lib_run paths '_gitwt_normalize_path /a/./b//c/../d/; _gitwt_normalize_path /..; _gitwt_normalize_path /'
  assert_output "$(printf '%s\n' /a/b/d / /)"
}

@test "abs_path: relative to the current folder, with ~ expanded" {
  lib_run paths "cd '$TMP'; HOME=/home/me; _gitwt_abs_path ./a/../b; _gitwt_abs_path '~/x'; _gitwt_abs_path '~'"
  assert_output "$(printf '%s\n' "$TMP/b" /home/me/x /home/me)"
}

@test "physical: an existing folder through symlinks, or nothing" {
  mkdir "$TMP/real"; ln -s "$TMP/real" "$TMP/link"
  lib_run paths "_gitwt_physical '$TMP/link'; echo '|'; _gitwt_physical '$TMP/missing'"
  assert_output "$(printf '%s\n' "$TMP/real" '|')"
}

@test "physical_of_gone: a gone folder through its parent's symlinks, or nothing" {
  mkdir -p "$TMP/real"
  ln -s "$TMP/real" "$TMP/link"
  local real
  real="$(cd "$TMP/real" && pwd -P)"
  lib_run paths "_gitwt_physical_of_gone '$TMP/link/gone'; echo '|'; _gitwt_physical_of_gone '$TMP/missing/gone'"
  assert_output "$(printf '%s\n' "$real/gone" '|')"
  lib_run paths "_gitwt_physical_of_gone /gone"
  assert_output "/gone"
}

@test "expand_tilde: ~ and ~/x become your home folder; ~user and others are unchanged" {
  lib_run paths 'HOME=/h; _gitwt_expand_tilde "~"; _gitwt_expand_tilde "~/a b"; _gitwt_expand_tilde "~u/x"; _gitwt_expand_tilde "a/~"'
  assert_output "$(printf '%s\n' /h "/h/a b" "~u/x" "a/~")"
}

@test "home_path: your home folder is written ~, other paths are unchanged" {
  lib_run paths 'HOME=/h; for p in /h "/h/a b" /hx /x/h; do _gitwt_home_path "$p"; echo "$shown"; done'
  assert_output "$(printf '%s\n' "~" "~/a b" /hx /x/h)"
  # A trailing slash on HOME, a home of /, and no HOME
  lib_run paths 'HOME=/h/; _gitwt_home_path /h/a; echo "$shown"; HOME=/; _gitwt_home_path /a; echo "$shown"; HOME=; _gitwt_home_path /a; echo "$shown"'
  assert_output "$(printf '%s\n' "~/a" /a /a)"
  # Homes given in place of $HOME: either spelling of it is written ~
  lib_run paths 'HOME=/link; for p in /link/a /real/a /other; do _gitwt_home_path "$p" /link /real/; echo "$shown"; done'
  assert_output "$(printf '%s\n' "~/a" "~/a" /other)"
}

@test "existing_ancestor and remove_created_dirs" {
  mkdir -p "$TMP/a"
  lib_run paths "_gitwt_existing_ancestor '$TMP/a/b/c'"
  assert_output "$TMP/a"
  mkdir -p "$TMP/a/b/c"; touch "$TMP/a/keep"
  lib_run paths "_gitwt_remove_created_dirs '$TMP/a/b/c' '$TMP/a/b'"
  assert [ ! -d "$TMP/a/b" ]
  assert [ -f "$TMP/a/keep" ]
}

@test "same_file: same contents, or symlinks with the same target" {
  echo x > "$TMP/1"; echo x > "$TMP/2"; echo y > "$TMP/3"
  ln -s t "$TMP/l1"; ln -s t "$TMP/l2"; ln -s u "$TMP/l3"
  lib_run paths "t='$TMP'; s() { _gitwt_same_file \"\$t/\$1\" \"\$t/\$2\" && echo same || echo differ; }; s 1 2; s 1 3; s l1 l2; s l1 l3; s 1 l1"
  assert_output "$(printf '%s\n' same differ same differ differ)"
}

@test "make_parents: creates missing folders, says the topmost, and can be undone" {
  mkdir -p "$TMP/a"
  lib_run paths "_gitwt_make_parents '$TMP/a/b/c' && echo \"[\$made_top]\"; _gitwt_make_parents '$TMP/a' && echo \"[\$made_top]\"; _gitwt_remove_created_dirs '$TMP/a/b/c' '$TMP/a/b'"
  assert_output "$(printf '%s\n' "[$TMP/a/b]" '[]')"
  assert [ -d "$TMP/a" ]
  assert [ ! -d "$TMP/a/b" ]
}

@test "make_parents: under a file it fails and leaves nothing behind" {
  touch "$TMP/file"
  lib_run paths "_gitwt_make_parents '$TMP/file/x/y' 2>/dev/null; echo \"rc=\$? [\$made_top]\""
  assert_output "rc=1 []"
}

@test "in_dir: at the folder, below it, or outside (whole components only)" {
  mkdir -p "$TMP/wt/src" "$TMP/wt-2"
  lib_run paths "cd '$TMP/wt' && _gitwt_in_dir '$TMP/wt' && echo \"in [\$inside_rest]\"; cd src && _gitwt_in_dir '$TMP/wt' && echo \"in [\$inside_rest]\"; cd '$TMP/wt-2'; _gitwt_in_dir '$TMP/wt' || echo out"
  assert_output "$(printf '%s\n' 'in []' 'in [/src]' 'out')"
}
