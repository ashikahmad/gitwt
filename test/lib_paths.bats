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

@test "rel_path: relative when inside the parent, else unchanged" {
  lib_run paths '_gitwt_rel_path /w/a/b /w; echo "$rel"; _gitwt_rel_path /x/y /w; echo "$rel"; _gitwt_rel_path /wx /w; echo "$rel"'
  assert_output "$(printf '%s\n' a/b /x/y /wx)"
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
