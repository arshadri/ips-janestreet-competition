/*
 * Tiny Tapeout wrapper for the IPS (Intelligent Peripheral Sequencer).
 * SPDX-License-Identifier: Apache-2.0
 *
 * Pin mapping:
 *   ui_in[0]  ALE        address latch enable
 *   ui_in[1]  RW         read = 1, write = 0
 *   ui_in[2]  PROG       programming cycle (A_D bus owns uio)
 *   ui_in[3]  REG_SRAM   SRAM = 1, register = 0
 *   ui_in[7:4] GPI[3:0]  general inputs (UART RX, RMII RX, ULPI DIR ...)
 *   uo_out    GPO[7:0]   general outputs (SPI CS/SCLK, UART TX, RMII TX ...)
 *   uio       GPIO[7:0]  A_D bus while PROG = 1, protocol data pins otherwise
 */

`default_nettype none

module tt_um_arshadri_ips (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  ips ips_inst (
      .clk      (clk),
      .rst_n    (rst_n),
      .ale      (ui_in[0]),
      .rw       (ui_in[1]),
      .prog     (ui_in[2]),
      .reg_sram (ui_in[3]),
      .gpi      (ui_in[7:4]),
      .gpio_in  (uio_in),
      .gpo      (uo_out),
      .gpio_out (uio_out),
      .gpio_oe  (uio_oe)
  );

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, 1'b0};

endmodule

`default_nettype wire
