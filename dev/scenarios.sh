#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Rebuilds the synthetic library several times and saves one report for each.
# TEST database only. Seed 1 was used while writing the code, the others were not.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p results
scenario() { # name, generator options, backtest options
  # shellcheck disable=SC2086 # options are split on purpose
  { perl dev/generate_history.pl --test-database $2; dev/backtest.sh --runs 200 $3; } > "results/$1.txt"
  echo "done: $1"
}
scenario seed-2 "--seed 2" ""
scenario seed-2-one-year-of-history "--seed 2" "--history 365"
scenario seed-3 "--seed 3" ""
scenario seed-4-local-holds-first "--seed 4 --local-priority" ""
scenario seed-1 "--seed 1" ""
