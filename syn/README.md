# IPS synthesis: gate count and area estimate

Estimates from Yosys logic synthesis of the `ips` top level, mapped to IHP
standard cells. These numbers are pre-layout cell area only. They do not
include routing, placement utilisation, the clock tree, power rings or pads.

The design has three `ips_thread` instances. Each thread has its own sequencer,
SRAM, register block, clock generator, timer, shift registers and an 8-deep
transmit FIFO and receive FIFO. `ips_axi` and `ips_iomux` are shared.

## Summary

| | |
|---|---|
| Standard cells | `sg13cmos5l_stdcell`, typical corner, 1.20 V, 25 °C |
| SRAM | `RM_IHPSG13_1P_256x32_c2_bm_bist` from `sg13g2_sram`, 3 instances |
| Total cell area | **434,201 µm²** |
| NAND2 equivalents | **~59,800 GE** total, ~39,400 GE without the SRAMs |
| Flip-flops | 3,212 |
| Fits a Tiny Tapeout 8x4 tile? | **Yes, at about 35% of the tile.** Place and route must confirm it |

A NAND2 equivalent (GE) is area ÷ the `sg13cmos5l_nand2_1` area of 7.2576 µm².

## Area breakdown

From a synthesis without flattening (see [By module](#by-module)), so the
total is about 1.5% more than the flattened result above.

| Part | Count | Area (µm²) | GE | Share |
|---|---|---|---|---|
| FIFOs, 8 × 32 bits | 6 | 127,556 | ~17,580 | 29% |
| SRAM macros, 256 × 32 | 3 | 148,466 | ~20,460 | 34% |
| Other thread logic | 3 threads | 156,686 | ~21,590 | 36% |
| Shared logic (`ips_axi`, `ips_iomux`, thread decode) | 1 | 8,111 | ~1,120 | 2% |
| **Total** | | **440,817** | **~60,740** | |

Each FIFO holds 256 bits of storage in flip-flops: 1,596 of the 3,222
flip-flops in this run are in the FIFOs.

Flip-flops alone are 3,212 × 48.99 µm² = 157,356 µm², or 36% of the flattened
total.

### By module

| Module | Instances | Area each (µm²) | Flip-flops each |
|---|---|---|---|
| `ips_ram` (SRAM macro and wrapper) | 3 | 49,837 | 1 |
| `ips_regs` | 3 | 24,728 | 295 |
| `ips_fifo` | 6 | 21,259 | 266 |
| `ips_rxshft` | 3 | 11,464 | 90 |
| `ips_txshft` | 3 | 5,421 | 39 |
| `ips_clkgen` | 3 | 3,657 | 34 |
| `ips_timer` | 3 | 3,571 | 33 |
| `ips_ram_ctrl` | 3 | 1,816 | 17 |
| `ips_thread` (FIFO load control, level conditions, STAT) | 3 | 1,223 | 11 |
| `ips_axi` | 1 | 5,234 | 66 |
| `ips` (thread decode and pin routing) | 1 | 2,355 | 0 |
| `ips_iomux` | 1 | 522 | 0 |

One thread comes to about 144,200 µm², and 92,400 µm² of that is its SRAM
and two FIFOs.

### Standard cells used

| Cell | Count | Cell | Count | Cell | Count |
|---|---|---|---|---|---|
| dfrbpq_1 | 3,212 | nand2_1 | 1,561 | inv_1 | 435 |
| mux2_1 | 2,036 | a21oi_1 | 1,347 | mux4_1 | 384 |
| o21ai_1 | 1,773 | nor2_1 | 1,070 | nand3_1 | 262 |
| a22oi_1 | 624 | and2_1 | 245 | a21o_1 | 173 |
| xnor2_1 | 172 | a221oi_1 | 154 | nand2b_1 | 142 |
| nor2b_1 | 135 | nor3_1 | 131 | nand4_1 | 128 |
| xor2_1 | 90 | nor4_1 | 85 | or2_1 | 41 |
| and3_1 | 27 | nand3b_1 | 16 | and4_1 | 13 |
| or3_1 | 12 | or4_1 | 8 | buf_1 | 6 |

All cell names have the prefix `sg13cmos5l_`. Many of the `mux2_1` and
`mux4_1` cells are the FIFO write enables and read multiplexers.

## Tiny Tapeout tile fit (IHP SG13CMOS5L)

Tile sizes come from `tech/ihp-sg13cmos5l/tile_sizes.yaml` on the
`ihp-sg13cmos5l` branch of
[tt-support-tools](https://github.com/TinyTapeout/tt-support-tools).
The 8x4 size was added on 2026-09-21
([issue #189](https://github.com/TinyTapeout/tt-support-tools/issues/189)).

| Tile | Size (µm) | Area (µm²) | Design fills | Verdict |
|---|---|---|---|---|
| 8x4 | 1724.16 × 710.64 | 1,225,264 | 35% | Fits; this is the configured tile |
| 6x4 | 1289.28 × 710.64 | 916,214 | 47% | Probably fits; confirm with place and route |
| 5x4 | 1071.84 × 710.64 | 761,692 | 57% | Possible, but the SRAMs no longer fit in one row |
| 4x4 | 854.40 × 710.64 | 607,170 | 72% | Too full to route |

Each SRAM macro is 416.64 × 118.78 µm and uses metal layers 1–4. Three of them
side by side take 1,249.92 µm, which fits across the 8x4 and 6x4 tiles but not
the 5x4 or 4x4.

Leaving the SRAMs out, the standard cells (285,735 µm²) would fill about a
quarter of the remaining 8x4 tile area. Only OpenROAD place and route will
show whether a smaller tile routes.

### Ways to make it smaller

| Change | Saves (µm²) | Cost |
|---|---|---|
| One SRAM shared by all three threads | 98,977 | Needs an arbiter between the three sequencers |
| 8-bit FIFOs instead of 32-bit | ~65,000 (estimate) | SPI words wider than 8 bits can't go through the FIFOs |
| Fewer FIFO entries (4 instead of 8) | ~45,000 (estimate) | Half the buffering |

The pin mapping to Tiny Tapeout's `ui_in`, `uo_out` and `uio` is unchanged:

| Tiny Tapeout pins | IPS pins |
|---|---|
| `ui_in[7:0]` | `ale`, `rw`, `prog`, `reg_sram`, `gpi[3:0]` |
| `uo_out[7:0]` | `gpo[7:0]` |
| `uio[7:0]` | `gpio[7:0]` |

## Caveats

- **The SRAM comes from sg13g2.** The cmos5l library in the PDK has no SRAMs,
  so the estimate uses the sg13g2 macro that `ips_ram.v` already instantiates.
  Confirm that the cmos5l shuttle accepts it.
- **cmos5l is only on the PDK's `dev` branch.** The `main` branch of
  IHP-Open-PDK has only `ihp-sg13g2`. `gates_ihp.sh` copies the cmos5l liberty
  file out of `origin/dev` without switching the PDK checkout.
- **FIFO storage uses reset flip-flops.** The FIFO memory has no reset, but
  cmos5l has no plain flip-flop without reset, so all 1,536 storage bits map to
  `dfrbpq_1` with the reset tied off.
- **Preset flip-flops cost extra.** 357 flip-flops are preset to 1 on reset.
  cmos5l has no non-scan flip-flop with an async set, so Yosys builds those
  from reset flip-flops with inverters.
- **Expected Yosys warnings.** Yosys warns that it can't read the scan
  flip-flop functions in the liberty file, and that it turns some arrays in
  `ips.v` into registers. Neither changes the result.

## How to reproduce

```
cd syn
./gates_ihp.sh          # IHP cmos5l cells + SRAM area (this report)
yosys -s gates.ys       # generic NAND2/NOT count, SRAM as a black box
```

`gates_ihp.sh` expects the PDK at `../../../IHP-Open-PDK`; set `PDK_ROOT` to use
another location. It writes:

- `lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib` and
  `lib/RM_IHPSG13_1P_256x32_c2_bm_bist_typ_1p20V_25C.lib`, the cmos5l
  standard-cell and SRAM liberty files copied from the PDK. `gates_ihp.ys`
  reads both from `lib/`, so delete them to pick up a different PDK
- `gates_ihp.log`, the full Yosys log
- `gates_ihp_stat.txt`, the cell and area summary

For the per-module table, change `synth -top ips -flatten` to `synth -top ips`
in `gates_ihp.ys`.

| File | Purpose |
|---|---|
| `gates_ihp.sh` | Copies the liberty files to `lib/` if needed and runs `gates_ihp.ys` |
| `gates_ihp.ys` | Synthesis mapped to cmos5l cells, with the SRAM area from its liberty file |
| `gates.ys` | Generic synthesis without a cell library; replaces `ips_ram` with an empty black box |

The generic `gates.ys` run gives 14,888 NAND2, 4,260 inverters and 3,209
flip-flops for the three-thread design, with the three SRAMs as black boxes.

### RTL change needed for synthesis

The `//synopsys translate_off` comment in `src/ips_ram.v` was moved inside the
`` `ifdef BEHV `` branch. Before the move, synthesis without `BEHV` (the SRAM
macro version) failed: the matching `translate_on` was removed along with the
`BEHV` code, so the `translate_off` region never ended. Simulation with
`+define+BEHV` is unchanged.
