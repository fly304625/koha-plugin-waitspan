#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Developer Certificate of Origin: fails when a commit in the range has no
# "Signed-off-by:" line naming its author (git commit -s writes it).
# Merge commits are skipped.
#
# Usage: scripts/check-dco.sh <revision-range>
set -euo pipefail
cd "$(dirname "$0")/.."

RANGE=${1:?usage: check-dco.sh <revision-range>}

status=0
while read -r sha; do
  author=$(git log -1 --format='%an <%ae>' "$sha")
  if ! git log -1 --format='%(trailers:key=Signed-off-by,valueonly)' "$sha" | grep -qxF "$author"; then
    echo "Commit ${sha:0:12} has no 'Signed-off-by: $author' (use git commit -s)." >&2
    status=1
  fi
done < <(git rev-list --no-merges "$RANGE")
[[ $status -eq 0 ]] && echo "DCO: OK"
exit $status
