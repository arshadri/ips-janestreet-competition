![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# IPS: Intelligent Peripheral Sequencer (Tiny Tapeout, IHP SG13CMOS5L)

IPS is a four-thread, micro-coded serial interface engine (SPI, I2C, I2S/PCM, UART, RMII Ethernet). This repository
is set up as a [Tiny Tapeout](https://tinytapeout.com) project for the IHP SG13CMOS5L process, in an 8x4 tile.

- [Datasheet: how it works and how to test it](docs/info.md)
- [Pre-layout gate count and area estimate](syn/README.md)

## Repository layout

| Path | What it is |
|---|---|
| [src/project.v](src/project.v) | Tiny Tapeout top module `tt_um_arshadri_ips`, a thin wrapper around `ips` |
| [src/](src/) | The IPS RTL (`ips.v` and its sub-modules, `ips_defs.vh`) |
| [src/sram_bb.v](src/sram_bb.v) | Blackbox declarations of the two IHP SRAM macros, for synthesis and linting |
| [src/config.json](src/config.json) | LibreLane configuration: clock, macro placement, SRAM power |
| [src/pdn_cfg.tcl](src/pdn_cfg.tcl), [librelane_plugin_sram_pdn.py](librelane_plugin_sram_pdn.py), [odb_stripes.py](odb_stripes.py) | SRAM power delivery, from Tiny Tapeout's [ttihp-cmos5l-sram-example](https://github.com/TinyTapeout/ttihp-cmos5l-sram-example) |
| [info.yaml](info.yaml) | Project metadata, source list and pinout |
| [test/](test/) | cocotb tests through the A_D programming bus, with the IHP SRAM models |
| [syn/](syn/) | Yosys gate count and area scripts (outside the Tiny Tapeout flow) |

`src/ips_lfsr.v`, `src/ips_lfsr_ram.v` and `src/ram.dat` are not part of the hardened design.

## SRAM macros

The design uses five IHP SRAM macros:

| Macro | Instances | Size (µm) | Use |
|---|---|---|---|
| `RM_IHPSG13_1P_256x32_c2_bm_bist` | 4 | 416.64 × 118.78 | Micro-code SRAM, one per thread |
| `RM_IHPSG13_1P_1024x32_c2_bm_bist` | 1 | 416.64 × 336.46 | Ethernet frame buffer (thread 3) |

The four 256x32 macros sit in a row along the bottom edge of the tile, with their pins facing up. The 1024x32 macro
sits at the top right, above thread 3's micro-code SRAM, with its pins facing down. The top left stays free for
the tile's I/O pins. The logic goes in between.

The SRAM power scheme comes from Tiny Tapeout's example. The example notes that it has not been proven in silicon yet.

## CI

On every push, GitHub Actions run:

- **gds**: hardens the design with LibreLane for `ihp-sg13cmos5l`. The job summary shows the cell counts,
  utilisation, timing and a render of the layout. The `tt_submission` artifact holds the GDS, LEF and gate-level
  netlist.
- **precheck**: Tiny Tapeout's DRC and tile checks on the GDS.
- **gl_test**: the cocotb tests on the gate-level netlist.
- **viewer**: a 3D view of the GDS on GitHub Pages (Settings → Pages → Source: GitHub Actions).
- **test**: the cocotb tests on the RTL.
- **docs**: checks `info.yaml` and `docs/info.md`.

After hardening, check that the SRAMs are powered. The `*-project-extendpowerstripes` step log lists the stripes it
put on each macro, LVS must match, and the IR drop report must say that all VPWR and VGND shapes are connected.

## Running the tests locally

```sh
cd test
pip install -r requirements.txt   # cocotb
make                              # needs Icarus Verilog
```

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that aims to make it easier and cheaper than ever to get your digital and
analog designs manufactured on a real chip. To learn more and get started, visit https://tinytapeout.com.
