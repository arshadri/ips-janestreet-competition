#!/usr/bin/env bash
# Run the IHP SG13CMOS5L gate count estimate (gates_ihp.ys).
# Copies the two liberty files gates_ihp.ys reads into lib/ from the PDK
# (PDK_ROOT, default ../../../IHP-Open-PDK), if not already there. The cmos5l
# std cells are only on the IHP-Open-PDK dev branch, so a file missing from
# the checkout is pulled from origin/dev with git show.
set -euo pipefail
cd "$(dirname "$0")"
PDK=${PDK_ROOT:-../../../IHP-Open-PDK}
mkdir -p lib
fetch() {                       # fetch <path in the PDK>
  local lib="lib/$(basename "$1")"
  if [ ! -s "$lib" ]; then
    if [ -f "$PDK/$1" ]; then cp "$PDK/$1" "$lib"
    else git -C "$PDK" show "origin/dev:$1" > "$lib"; fi
  fi
}
fetch ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
fetch ihp-sg13g2/libs.ref/sg13g2_sram/lib/RM_IHPSG13_1P_256x32_c2_bm_bist_typ_1p20V_25C.lib
yosys -q -l gates_ihp.log -s gates_ihp.ys
sed -n "/Number of cells/,\$p" gates_ihp_stat.txt
