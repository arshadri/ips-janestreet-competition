#!/usr/bin/env bash
# Run the IHP SG13CMOS5L gate count estimate (gates_ihp.ys).
# The cmos5l std cells are only on the IHP-Open-PDK dev branch, so the
# liberty is pulled from there with git show if not already present.
set -euo pipefail
cd "$(dirname "$0")"
PDK=${PDK_ROOT:-../../IHP-Open-PDK}
LIB=lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
SRC=ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
mkdir -p lib
if [ ! -s "$LIB" ]; then
  if [ -f "$PDK/$SRC" ]; then cp "$PDK/$SRC" "$LIB"
  else git -C "$PDK" show "origin/dev:$SRC" > "$LIB"; fi
fi
yosys -q -l gates_ihp.log -s gates_ihp.ys
sed -n "/Number of cells/,\$p" gates_ihp_stat.txt
