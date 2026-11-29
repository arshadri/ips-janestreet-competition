 `include "ips_defs.vh"
 module ips_lfsr (
   // inputs
        clk,                          // from top
        rst_n,                        // from top

        lfsr_seed,                    // from ips_regs
        lfsr_load,                    // from ips_regs
        lfsr_calc,                    // from ips_regs

        wr_lfsr_sel,                  // from ips_axi
        wr_addr,                      // from ips_axi
        wr_en,                        // from ips_axi
        wr_data,                      // from ips_axi
        wr_be,                        // from ips_axi
        rd_lfsr_sel,                  // from ips_axi
        rd_addr,                      // from ips_axi
        rd_en,                        // from ips_axi

  // outputs
        rd_data,                      // to ips_axi
        rd_lfsr_rdy,                  // to ips_axi
        wr_lfsr_rdy,                  // to ips_axi
        lfsr_addr,                    // to ips_lfsr_mem
        lfsr_re                       // to ips_lfsr_mem
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // from top
  input         rst_n;                // from top

  input   [8:0] lfsr_seed;            // LFSR Seed
  input         lfsr_load;            // LFSR load seed
  input         lfsr_calc;            // LFSR calculate
  input         wr_lfsr_sel;          // Write Block select from ips_axi
  input   [3:0] wr_be;                // Write byte enable from ips_axi
  input   [8:0] wr_addr;              // Write Address from ips_axi
  input         wr_en;                // Write enable from ips_axi
  input  [31:0] wr_data;              // Write data from ips_axi
  input         rd_lfsr_sel;          // Read Block select from ips_axi
  input         rd_en;                // Read enable from ips_axi
  input   [8:0] rd_addr;              // Read Address from ips_axi

/*******************************************************************************
  outputs
*******************************************************************************/
  output        lfsr_re;              // LFSR memory read enable
  output  [8:0] lfsr_addr;            // LFSR memory address
  output [31:0] rd_data;              // Read data to ips_axi
  output        rd_lfsr_rdy;          // Read Data ready to ips_axi
  output        wr_lfsr_rdy;          // Write Data ready to ips_axi
/*******************************************************************************
  wires and regs
*******************************************************************************/
  logic  [31:0] rd_data;              // Read data to ips_axi
  logic         rd_lfsr_rdy;          // Read Data ready to ips_axi
  logic         wr_lfsr_rdy;          // Write Data ready to ips_axi
  logic         lfsr_re;              // LFSR read enable
  logic   [8:0] lfsr_sr;              // LFSR shift register
  logic         ram_re;               // RAM Read enable
  logic   [8:0] lfsr_addr;            // RAM Read address

/*******************************************************************************
  LFSR implementation
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      lfsr_sr <= 9'b0;
    else if (lfsr_load)
      lfsr_sr <= lfsr_seed;
    else if (lfsr_calc)
    begin
      lfsr_sr[8] <= lfsr_sr[8] ^ lfsr_sr[7];
      lfsr_sr[7] <= lfsr_sr[7] ^ lfsr_sr[6];
      lfsr_sr[6] <= lfsr_sr[5];
      lfsr_sr[5] <= lfsr_sr[5] ^ lfsr_sr[4];
      lfsr_sr[4] <= lfsr_sr[3];
      lfsr_sr[3] <= lfsr_sr[2];
      lfsr_sr[2] <= lfsr_sr[2] ^ lfsr_sr[1];
      lfsr_sr[1] <= lfsr_sr[0];
      lfsr_sr[0] <= lfsr_sr[8];
    end
  end

  assign lfsr_addr = rd_lfsr_sel ? rd_addr : lfsr_sr;
  assign ram_re = rd_lfsr_sel ? rd_en : lfsr_re;

/*******************************************************************************
  LFSR Memory read enable
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      lfsr_re <= 1'b0;
    else
      lfsr_re <= lfsr_calc;
  end

/*******************************************************************************
  Ready generation logic
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_lfsr_rdy <= 1'b0;
    else
      rd_lfsr_rdy <= (rd_en & rd_lfsr_sel);
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      wr_lfsr_rdy <= 1'b0;
    else
      wr_lfsr_rdy <= (wr_en & wr_lfsr_sel);
  end

/*******************************************************************************
  IPS LFSR RAM
*******************************************************************************/
  ips_ram ips_lfsr_ram (
    // inputs
        .clk              (clk),               // from top
        .rst_n            (rst_n),             // from top
        .addr             (lfsr_addr),         // from ram controller
        .wdata            (wr_data),           // from AXI controller
        .we               (wr_en),             // from ram controller
        .re               (ram_re),            // from ram controller

    // outputs
        .rdata            (rd_data)            // to ram controller
        );

 endmodule
