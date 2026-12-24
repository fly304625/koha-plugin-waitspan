#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Runs backtest.pl in parallel parts and prints one report.
set -euo pipefail
cd "$(dirname "$0")/.."
parts="${PARTS:-4}"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
pids=()
for ((i = 0; i < parts; i++)); do
  perl dev/backtest.pl --json --share "$i/$parts" "$@" > "$out/$i.json" &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done
perl dev/backtest.pl --merge "$out"/*.json
