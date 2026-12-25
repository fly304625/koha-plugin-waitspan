#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The shipped plugin must not reference other servers.
# XML namespace identifiers are not requests and are allowed.
set -euo pipefail
cd "$(dirname "$0")/.."

ALLOW='^https?://www\.w3\.org/(1999/xhtml|2000/svg|1998/Math/MathML|1999/xlink|XML/1998/namespace)$'
found=$(grep -rhoE "https?://[^\"'\`) <>]+" Koha/ --include='*.js' --include='*.css' --include='*.tt' --include='*.inc' --include='*.json' \
  | grep -vE "$ALLOW" | sort -u || true)

if [[ -n "$found" ]]; then
  echo "External URLs found in the plugin bundle:" >&2
  echo "$found" >&2
  exit 1
fi
echo "external URL guard: OK"
