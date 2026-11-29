`include "ips_defs.vh"
 module ips_ram (
   // input
        clk,                          // from top
        rst_n,                        // from top

        addr,                         // from ram controllers
        wdata,                        // from ram controller
        we,                           // from ram controller
        re,                           // from ram controller

   // output
        rdata                         // to ram controller
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input   [7:0] addr;                 // Address
  input  [31:0] wdata;                // Write data
  input         we;                   // Write enable
  input         re;                   // Read enable

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] rdata;                // Read data

/*******************************************************************************
  wires
*******************************************************************************/
  logic  [31:0] rdata;                // Read data
  logic  [31:0] rdata_r;              // Registered read data
  logic   [7:0] addr_r;               // Registered address
  logic         re_r;                 // Registered read enable
  logic  [31:0] mem [0:255];          // Memory Declaration

/*******************************************************************************
  IPS RAM
*******************************************************************************/
  //X_RAMB16_S36 ram1 (.DO(rdata), .DOP(), .ADDR(addr), .CLK(clk), .DI(wdata), .DIP(4'h0), .EN(we|re), .SSR(~rst_n), .WE(we));
  `ifdef BEHV
  `ifdef FPGA
  // FPGA build: synthesis reads the micro-code into the block RAM init.
  // IPS_RAM_FILE is relative to the directory synthesis runs in.
  `ifndef IPS_RAM_FILE
    `define IPS_RAM_FILE "../src/ram.dat"
  `endif
  initial
    $readmemb(`IPS_RAM_FILE,mem);
  `endif
  //synopsys translate_off
  // +RAM_DAT=<path> overrides the default micro-code file
  initial
  begin : load_ram
    string ram_dat;
    if (!$value$plusargs("RAM_DAT=%s", ram_dat))
      ram_dat = "../../src/ram.dat";
    $readmemb(ram_dat,mem);
  end
  //synopsys translate_on
  // Register address and read enable signal for read case
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      addr_r <= 8'h00;
      re_r <= 1'b0;
    end
    else
    begin
      addr_r <= addr;
      re_r <= re;
    end
  end

  // Write data to memory
  always @ (posedge clk)
  begin
    if (we)
      mem[addr] <= wdata;
  end

/*
  // Read data from memory
  //always @ (addr_r or rdata_r or re_r)
  //begin
  assign rdata = re_r ? mem[addr_r] : rdata_r;
  //end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rdata_r <= `IPS_IDLE_WORD;
    else
      rdata_r <= rdata;
  end
*/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rdata <= `IPS_IDLE_WORD;
    else if (re)
      rdata <= mem[addr];
  end
`else
  // The macro has no reset: its output is undefined until the first read.
  // Until then return the idle word, as the behavioural model does.
  logic  [31:0] ram_dout;             // Macro read data
  logic         rd_vld;               // A read has been done since reset

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_vld <= 1'b0;
    else if (re)
      rd_vld <= 1'b1;
  end

  assign rdata = rd_vld ? ram_dout : `IPS_IDLE_WORD;

  RM_IHPSG13_1P_256x32_c2_bm_bist ram_inst(
    .A_CLK            (clk),
    .A_MEN            (1'b1),
    .A_WEN            (we),
    .A_REN            (re),
    .A_ADDR           (addr),
    .A_DIN            (wdata),
    .A_DLY            (1'b1),
    .A_DOUT           (ram_dout),
    .A_BM             (32'hffff_ffff),
    .A_BIST_CLK       (1'b0),
    .A_BIST_EN        (1'b0),
    .A_BIST_MEN       (1'b0),
    .A_BIST_WEN       (1'b0),
    .A_BIST_REN       (1'b0),
    .A_BIST_ADDR      (8'h0),
    .A_BIST_DIN       (32'h0),
    .A_BIST_BM        (32'h0)
);
`endif
 endmodule
