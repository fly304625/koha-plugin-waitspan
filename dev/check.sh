#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Formats, lints and runs the unit tests.
set -euo pipefail
cd "$(dirname "$0")/.."
mapfile -t files < <(find Koha dev t -name '*.p[ml]' -o -name '*.t')
perltidy --profile=.perltidyrc -b -bext=/ "${files[@]}"
perlcritic --quiet --verbose '%f:%l %m (%p)\n' --profile .perlcriticrc "${files[@]}" || true
prove t/unit
