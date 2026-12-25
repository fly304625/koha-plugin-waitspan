#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds dist/waitspan-v<version>.kpz and its checksum. The same commit always
# gives the same file: fixed timestamps and modes, sorted entries. It holds the
# tracked files under Koha/, the generated script with its two JSON files, and
# the licence. Run "npm run build" in frontend/ first.
set -euo pipefail
cd "$(dirname "$0")/.."

plugin=Koha/Plugin/Waitspan
version=$(sed -n "s/^our \$VERSION = '\(.*\)';/\1/p" "$plugin.pm")
[[ -n "$version" ]] || { echo "No \$VERSION in $plugin.pm" >&2; exit 1; }
[[ -f "$plugin/bundle.json" && -f "$plugin/staticapi.json" ]] || { echo "Build the frontend first" >&2; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
{ git ls-files Koha; ls "$plugin"/assets/*.js "$plugin/bundle.json" "$plugin/staticapi.json"; } \
  | xargs -d '\n' cp --parents -t "$stage"
cp LICENSE "$stage/$plugin/LICENSE"
find "$stage" -type f -exec chmod 644 {} +
find "$stage" -exec touch -d "@$(git log -1 --format=%ct)" {} +

mkdir -p dist
kpz="$PWD/dist/waitspan-v$version.kpz"
rm -f "$kpz"
(cd "$stage" && find Koha -type f | LC_ALL=C sort | TZ=UTC zip -X -q -D "$kpz" -@)
cd dist && sha256sum "$(basename "$kpz")" | tee "$kpz.sha256"
