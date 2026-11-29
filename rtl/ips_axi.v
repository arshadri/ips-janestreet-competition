 `include "ips_defs.vh"
 module ips_axi (
   // inputs
        clk,                          // from top
        rst_n,                        // from top

        ale,                          // from top
        prog,                         // from top
        reg_sram,                     // from top
        rw,                           // from top
        ad,                           // from top

        wr_ips_rdy,                   // from ips_seq
        rd_ips_rdy,                   // from ips_seq
        rd_ips_data,                  // from ips_seq
        wr_reg_rdy,                   // from ips_regs
        rd_reg_rdy,                   // from ips_regs
        rd_reg_data,                  // from ips_regs

  // outputs
        wr_ips_sel,                   // to ips_seq
        wr_en,                        // to ips_seq
        wr_be,                        // to ips_seq
        wr_data,                      // to ips_seq
        wr_addr,                      // to ips_seq
        rd_ips_sel,                   // to ips_seq
        rd_en,                        // to ips_seq
        rd_addr,                      // to ips_seq
        rd_reg_sel,                   // to ips_regs
        wr_reg_sel,                   // to ips_regs
        ad_oe,                        // to top
        data_out                      // to top
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // from top
  input         rst_n;                // from top

  input         ale;                  // from top
  input         prog;                 // from top
  input         reg_sram;             // from top, SRAM=1, Register=0
  input         rw;                   // from top
  input   [7:0] ad;                   // from top

  input         wr_ips_rdy;           // IPS seq write ready
  input         rd_ips_rdy;           // IPS seq read ready
  input  [31:0] rd_ips_data;          // IPS seq read data
  input         wr_reg_rdy;           // IPS reg write ready
  input         rd_reg_rdy;           // IPS reg read ready
  input  [31:0] rd_reg_data;          // IPS reg read data

/*******************************************************************************
  outputs
*******************************************************************************/
  output        wr_ips_sel;           // IPS seq write select
  output        wr_reg_sel;           // IPS reg write select
  output        wr_en;                // IPS write enable
  output  [3:0] wr_be;                // IPS write byte enable
  output [31:0] wr_data;              // IPS write data
  output  [7:0] wr_addr;              // IPS write address
  output        rd_ips_sel;           // IPS read select
  output        rd_reg_sel;           // IPS read select
  output        rd_en;                // IPS read enable
  output        ad_oe;                // AD BUS output enable
  output  [7:0] rd_addr;              // IPS read address
  output  [7:0] data_out;             // Read data to A_D bus

/*******************************************************************************
  wires and regs
*******************************************************************************/
  logic         wr_en;                // Register write enable
  logic   [3:0] wr_be;                // Register write byte enable
  logic  [31:0] wr_data;              // Register write data
  logic   [7:0] wr_addr;              // Register write address
  logic         rd_en;                // Register read enable
  logic   [3:0] rd_be;                // Register read byte enable
  logic   [7:0] rd_addr;              // Register read address
  logic  [31:0] rem_rdata;            // Remember read data
  logic         wr_ips_sel;           // IPS seq write select
  logic         rd_ips_sel;           // IPS seq read select
  logic         wr_reg_sel;           // IPS reg write select
  logic         rd_reg_sel;           // IPS reg read select

  logic   [7:0] addr;                 // Address
  logic   [5:0] ale_d;                // ALE shift to capture four data beats
  logic         wr_cyc;               // Write cycle
  logic         rd_cyc;               // Read cycle
  logic         ram_sel;              // RAM select
  logic         reg_sel;              // Register select
  // logic         wr;
  logic         ad_oe;                // AD BUS output enable
  logic   [7:0] data_out;             // Read data to A_D bus
  logic   [3:0] rd_reg_rdy_i;         // Register read ready delay
  logic   [3:0] rd_ips_rdy_i;         // IPS SRAM read ready delay

/*******************************************************************************
  Read enable decode of registers
*******************************************************************************/
  assign rd_reg_sel = rd_cyc & reg_sel;
  assign rd_ips_sel = rd_cyc & ram_sel;
  //assign rd_be      = rd_cyc ? (reg_sel ? ale_d[3:0] : ale_d[4:1]) : 4'h0;
  assign rd_be      = rd_cyc ? (reg_sel ? ale_d[4:1] : ale_d[4:1]) : 4'h0;
  assign rd_en      = rd_cyc ? ale_d[0] : 1'b0;
  assign rd_addr    = addr;
  assign ad_oe      = rd_cyc ? |ale_d[5:2] : 4'h0;

/*******************************************************************************
  Write enable decode of registers
*******************************************************************************/
  /* working logic for byte enable
  assign wr_reg_sel = wr_cyc & reg_sel;
  assign wr_ips_sel = wr_cyc & ram_sel;
  assign wr_be      = ale_d[4:1];//{4{ale_d[3]}};//wr_cyc ? ale_d[4:1] : 4'h0;
  assign wr_en      = wr_cyc ? |ale_d[4:1] : 1'b0;
  assign wr_addr    = addr;
  */
  assign wr_reg_sel = wr_cyc & reg_sel;
  assign wr_ips_sel = wr_cyc & ram_sel;
  //ale_d[4:1];//{4{ale_d[3]}};//wr_cyc ? ale_d[4:1] : 4'h0;
  assign wr_be      = wr_cyc ? 4'hf : 4'h0;
  assign wr_en      = wr_cyc ? ale_d[4] : 1'b0;
  assign wr_addr    = addr;

/*******************************************************************************
  Latch control signals
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      addr    <= 'h0;
      wr_cyc  <= 1'b0;
      rd_cyc  <= 1'b0;
      ram_sel <= 1'b0;
      reg_sel <= 1'b0;
    end
    //else if (wr_ips_rdy | rd_ips_rdy | (wr_reg_rdy & ale_d[4]) | (rd_cyc & ale_d[4]))
    //else if (wr_ips_rdy | rd_ips_rdy_i[3] | wr_reg_rdy | rd_reg_rdy_i[2])
    else if (wr_ips_rdy | rd_ips_rdy_i[3] | wr_reg_rdy | rd_reg_rdy_i[3])
    begin
      addr    <= 'h0;
      wr_cyc  <= 1'b0;
      rd_cyc  <= 1'b0;
      ram_sel <= 1'b0;
      reg_sel <= 1'b0;
    end
    else if (ale)
    begin
      addr    <= ad;
      wr_cyc  <= ~rw & prog;
      rd_cyc  <= rw & prog;
      ram_sel <= reg_sram & prog;
      reg_sel <= ~reg_sram & prog;
    end
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ale_d <= 'b0;
    else
      ale_d <= {ale_d[4],ale_d[3],ale_d[2],ale_d[1],ale_d[0],(ale & prog)};
  end

/*******************************************************************************
  Write data
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      wr_data <= 'b0;
    else if (wr_cyc)
    begin
      //case(wr_be)
      case (ale_d[3:0])
      4'b0001: wr_data[7:0]   <= ad;
      4'b0010: wr_data[15:8]  <= ad;
      4'b0100: wr_data[23:16] <= ad;
      4'b1000: wr_data[31:24] <= ad;
      endcase
    end
  end

  /*
  always @ (*)
  begin
    wr_data = ad;
  end
  */

/*******************************************************************************
  Register read mux
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      data_out <= 'b0;
    else if (rd_cyc)
    begin
      case ({rd_ips_sel,rd_reg_sel,rd_be})
      {1'b0,1'b1,4'b0001}: data_out <= rd_reg_data[7:0];
      {1'b0,1'b1,4'b0010}: data_out <= rd_reg_data[15:8];
      {1'b0,1'b1,4'b0100}: data_out <= rd_reg_data[23:16];
      {1'b0,1'b1,4'b1000}: data_out <= rd_reg_data[31:24];
      {1'b1,1'b0,4'b0001}: data_out <= rd_ips_data[7:0];
      {1'b1,1'b0,4'b0010}: data_out <= rd_ips_data[15:8];
      {1'b1,1'b0,4'b0100}: data_out <= rd_ips_data[23:16];
      {1'b1,1'b0,4'b1000}: data_out <= rd_ips_data[31:24];
      endcase
    end
  end

/*******************************************************************************
  Internal read ready generation. Three clocks after rd_*_rdy comes from ips or
  reg block. It takes 4 cycles to push out the read data
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_reg_rdy_i <= 'b0;
    //else if (ale_d[4])
    else if (ale_d[5])
      rd_reg_rdy_i <= 'b0;
    else
      rd_reg_rdy_i <= {rd_reg_rdy_i[2],rd_reg_rdy_i[1],rd_reg_rdy_i[0],rd_reg_rdy};
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_ips_rdy_i <= 'b0;
    //else if (ale_d[4])
    else if (ale_d[5])
      rd_ips_rdy_i <= 'b0;
    else
      rd_ips_rdy_i <= {rd_ips_rdy_i[2],rd_ips_rdy_i[1],rd_ips_rdy_i[0],rd_ips_rdy};
  end

 endmodule
