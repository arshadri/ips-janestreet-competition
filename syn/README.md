# IPS synthesis: gate count and area estimate

Estimates from Yosys logic synthesis of the `ips` top level, mapped to IHP
standard cells. These numbers are pre-layout cell area only. They do not
include routing, placement utilisation, the clock tree, power rings or pads.

The design has four `ips_thread` instances. Each thread has its own sequencer,
SRAM, register block, clock generator, shift registers and a 16-deep transmit
FIFO and receive FIFO. `ips_axi` and `ips_iomux` are shared.

## Summary

| | |
|---|---|
| Standard cells | `sg13cmos5l_stdcell`, typical corner, 1.20 V, 25 °C |
| SRAM | `RM_IHPSG13_1P_256x32_c2_bm_bist` from `sg13g2_sram`, 4 instances |
| Total cell area | **717,279 µm²** |
| NAND2 equivalents | **~98,800 GE** total, ~71,600 GE without the SRAMs |
| Flip-flops | 6,240 |
| Fits a Tiny Tapeout 8x4 tile? | **Yes, at about 59% of the tile.** Place and route must confirm it |

A NAND2 equivalent (GE) is area ÷ the `sg13cmos5l_nand2_1` area of 7.2576 µm².

The single-thread design without FIFOs was 99,193 µm² (8% of the 8x4 tile).
Four threads with FIFOs are 7.2 times that.

## Area breakdown

| Part | Count | Area (µm²) | GE | Share |
|---|---|---|---|---|
| FIFOs, 16 × 32 bits | 8 | 334,996 | ~46,160 | 47% |
| SRAM macros, 256 × 32 | 4 | 197,954 | ~27,280 | 28% |
| Other thread logic | 4 threads | 180,575 | ~24,880 | 25% |
| Shared logic (`ips_axi`, `ips_iomux`, thread decode) | 1 | 3,754 | ~520 | 0.5% |
| **Total** | | **717,279** | **~98,830** | |

The FIFOs are almost half the design. Each one holds 512 bits of storage in
flip-flops: 4,200 of the 6,240 flip-flops are in the FIFOs.

Flip-flops alone are 6,240 × 48.99 µm² = 305,690 µm², or 43% of the total.

### By module

From a synthesis without flattening, so each module is optimised on its own.
The totals come to about 725,900 µm², 1% more than the flattened result above.

| Module | Instances | Area each (µm²) | Flip-flops each |
|---|---|---|---|
| `ips_ram` (SRAM macro) | 4 | 49,488 | 0 |
| `ips_fifo` | 8 | 41,933 | 525 |
| `ips_regs` | 4 | 24,715 | 295 |
| `ips_rxshft` | 4 | 7,021 | 72 |
| `ips_txshft` | 4 | 4,599 | 38 |
| `ips_clkgen` | 4 | 3,657 | 34 |
| `ips_timer` | 4 | 3,571 | 33 |
| `ips_ram_ctrl` | 4 | 2,191 | 25 |
| `ips_thread` (FIFO load control) | 4 | 176 | 2 |
| `ips_axi` | 1 | 5,234 | 66 |
| `ips` (thread decode and pin routing) | 1 | 2,994 | 0 |
| `ips_iomux` | 1 | 548 | 0 |

One thread comes to about 179,300 µm², and 133,500 µm² of that is its SRAM
and two FIFOs.

### Standard cells used

| Cell | Count | Cell | Count | Cell | Count |
|---|---|---|---|---|---|
| dfrbpq_1 | 6,240 | nand2_1 | 1,520 | inv_1 | 497 |
| mux2_1 | 5,182 | mux4_1 | 1,216 | and2_1 | 317 |
| o21ai_1 | 1,476 | a22oi_1 | 848 | a221oi_1 | 226 |
| a21oi_1 | 1,176 | nor2_1 | 848 | nor2b_1 | 200 |
| a21o_1 | 189 | nand2b_1 | 184 | nand3_1 | 176 |
| xnor2_1 | 115 | nand4_1 | 103 | nor3_1 | 87 |
| xor2_1 | 66 | or2_1 | 60 | nor4_1 | 48 |
| and3_1 | 37 | and4_1 | 10 | or3_1 | 9 |
| nand3b_1 | 8 | buf_1 | 4 | or4_1 | 2 |

All cell names have the prefix `sg13cmos5l_`. Most of the `mux2_1` and
`mux4_1` cells are the FIFO write enables and read multiplexers.

## Tiny Tapeout tile fit (IHP SG13CMOS5L)

Tile sizes come from `tech/ihp-sg13cmos5l/tile_sizes.yaml` on the
`ihp-sg13cmos5l` branch of
[tt-support-tools](https://github.com/TinyTapeout/tt-support-tools).
The 8x4 size was added on 2026-09-21
([issue #189](https://github.com/TinyTapeout/tt-support-tools/issues/189)).

| Tile | Size (µm) | Area (µm²) | Design fills | Verdict |
|---|---|---|---|---|
| 8x4 | 1724.16 × 710.64 | 1,225,264 | 59% | Fits; confirm with place and route |
| 6x4 | 1289.28 × 710.64 | 916,214 | 78% | Too full to route |
| 5x4 | 1071.84 × 710.64 | 761,692 | 94% | No |
| 4x4 | 854.40 × 710.64 | 607,170 | 118% | No |

Each SRAM macro is 416.64 × 118.78 µm and uses metal layers 1–4. Four of them
fit side by side across the 8x4 tile (1,666.56 µm of its 1,724.16 µm), or in a
2 × 2 block of 833.28 × 237.56 µm.

Leaving the SRAMs out, the standard cells (519,325 µm²) would fill roughly
half of the remaining tile area. That is a normal placement density, but only
OpenROAD place and route will show whether it routes.

### Ways to make it smaller

| Change | Saves (µm²) | Cost |
|---|---|---|
| 8-bit FIFOs instead of 32-bit | ~250,000 (estimate) | SPI words wider than 8 bits can't go through the FIFOs |
| One SRAM shared by all four threads | 148,465 | Needs an arbiter between the four sequencers |
| Fewer FIFO entries (8 instead of 16) | ~165,000 (estimate) | Less buffering than a 16550 |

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
  cmos5l has no plain flip-flop without reset, so all 4,096 storage bits map to
  `dfrbpq_1` with the reset tied off.
- **Preset flip-flops cost extra.** 456 flip-flops are preset to 1 on reset.
  cmos5l has no non-scan flip-flop with an async set, so Yosys builds those
  from reset flip-flops with inverters.
- **Expected Yosys warnings.** Yosys warns about limited tri-state support
  (`ips_iomux.v` lines 273–274) and about not reading the scan flip-flop
  functions. Neither changes the result.

## How to reproduce

```
cd syn
./gates_ihp.sh          # IHP cmos5l cells + SRAM area (this report)
yosys -s gates.ys       # generic NAND2/NOT count, SRAM as a black box
```

`gates_ihp.sh` expects the PDK at `../../IHP-Open-PDK`; set `PDK_ROOT` to use
another location. It writes:

- `lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib`, the cmos5l liberty file copied
  from the PDK
- `gates_ihp.log`, the full Yosys log
- `gates_ihp_stat.txt`, the cell and area summary

For the per-module table, change `synth -top ips -flatten` to `synth -top ips`
in `gates_ihp.ys`.

| File | Purpose |
|---|---|
| `gates_ihp.sh` | Fetches the cmos5l liberty file if needed and runs `gates_ihp.ys` |
| `gates_ihp.ys` | Synthesis mapped to cmos5l cells, with the SRAM area from its liberty file |
| `gates.ys` | Generic synthesis without a cell library; replaces `ips_ram` with an empty black box |

The generic `gates.ys` run gives 22,188 NAND2, 7,392 inverters and 6,240
flip-flops for the four-thread design, with the four SRAMs as black boxes.

### RTL change needed for synthesis

The `//synopsys translate_off` comment in `rtl/ips_ram.v` was moved inside the
`` `ifdef BEHV `` branch. Before the move, synthesis without `BEHV` (the SRAM
macro version) failed: the matching `translate_on` was removed along with the
`BEHV` code, so the `translate_off` region never ended. Simulation with
`+define+BEHV` is unchanged.
