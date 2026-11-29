 module ips_clkgen (
   // input
        clk,                          // from top
        rst_n,                        // from top
        clkgen_en,                    // from ips_seq
        clkgen_pol,                   // from ips_regs
        clkgen_rst,                   // from ips_regs
        clkgen_div,                   // from ips_regs
        ld_clkgen,                    // from ips_regs

   // output
        sclk,                         // to ips_seq
        sclk_pul,                     // to ips_seq
        rxtx_pos,                     // to ips_tx_shft, ips_rx_shft
        rxtx_neg                      // to ips_tx_shft, ips_rx_shft
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input         clkgen_en;            // Clock generator enable
  input         clkgen_pol;           // Serial clock polarity
  input         clkgen_rst;           // Reset clock generator
  input  [31:0] clkgen_div;           // Clock divider value
  input         ld_clkgen;            // Load clock generator divider

/*******************************************************************************
  outputs
*******************************************************************************/
  output        sclk;                 // Serial clock
  output        sclk_pul;             // Serial clock pulse
  output        rxtx_pos;             // Receive/Transmit positive edge
  output        rxtx_neg;             // Receive/Transmit negative edge

/*******************************************************************************
  wires
*******************************************************************************/
  logic         sclk_pul;             // Serial clock pulse

  logic  [31:0] timer_cnt;            // Timer count
  logic         sclk;                 // Serial clock
  logic         sclk_del;             // Serial clock delayed version

/*******************************************************************************
  IPS Clock Generator
*******************************************************************************/
  // Counter for counting the clock divider value
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      timer_cnt <= 32'hffff_ffff;
    else if (clkgen_rst)
      timer_cnt <= 32'hffff_ffff;
    else if (ld_clkgen)
      timer_cnt <= clkgen_div;
    else if (timer_cnt == 32'h0000_0000)
      timer_cnt <= clkgen_div;
    else if (clkgen_en)
      timer_cnt <= timer_cnt - 1'b1;
  end

  // Generate the serial clock
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      sclk <= 1'b1;
    else if (clkgen_rst)
      sclk  <= 1'b1;
    else if (timer_cnt == 32'h0000_0001)
      sclk <= ~sclk;
  end

  // Generate a serial clock pulse
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      sclk_del <= 1'b1;
    else
      sclk_del  <= sclk;
  end

  assign sclk_pul = (clkgen_pol) ? (~sclk_del & sclk) : (sclk_del & ~sclk);
  assign rxtx_pos = (sclk_del & ~sclk);
  assign rxtx_neg = (~sclk_del & sclk);

 endmodule
