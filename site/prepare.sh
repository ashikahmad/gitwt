#!/usr/bin/env bash
# Copies the usage guide into this site, one page per section (see split_guide.rb), and
# builds the playground page from the behaviour spec and help text (see playground/build.rb).
# The landing page (index.html) is written by hand.
# Usage: site/prepare.sh <repo-root> <site-dir>
set -euo pipefail
repo="$1" out="$2"

ruby "$(dirname "$0")/split_guide.rb" "$repo/docs/usage.md" "$out"

cp "$repo/icon.svg" "$out/icon.svg"
cp "$repo/assets/icon/gitwt-icon-small.svg" "$out/icon-small.svg"

mkdir -p "$out/playground"
ruby "$(dirname "$0")/playground/build.rb" "$out/playground/index.html" "$repo"
