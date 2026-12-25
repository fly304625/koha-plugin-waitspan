#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The README exists in English, Swedish and Ukrainian with the same structure:
# headings, list items, numbered steps and command lines in the same order.
set -euo pipefail
cd "$(dirname "$0")/.."

outline() { sed -nE 's/^(#+|-|[0-9]+\.) .*/\1/p; s/^    ([^#]*[^# ]).*/\1/p' "$1"; }

status=0
for lang in sv uk; do
  if ! diff <(outline README.md) <(outline "README.$lang.md"); then
    echo "README.$lang.md does not follow README.md" >&2
    status=1
  fi
done
[[ $status -eq 0 ]] && echo "READMEs: OK"
exit $status
