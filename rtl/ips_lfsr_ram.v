 module ips_lfsr_ram (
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

  input   [9:0] addr;                 // Address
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
  logic   [9:0] addr_r;               // Registered address
  logic         re_r;                 // Registered read enable
  logic  [31:0] memLfsr [0:1023];     // Memory Declaration

/*******************************************************************************
  IPS RAM
*******************************************************************************/
  //X_RAMB16_S36 ram1 (.DO(rdata), .DOP(), .ADDR(addr), .CLK(clk), .DI(wdata), .DIP(4'h0), .EN(we|re), .SSR(~rst_n), .WE(we));
  //synopsys translate_off
  //initial
  // $readmemb("../rtl/ram.dat",mem);
  //synopsys translate_on
  // Register address and read enable signal for read case
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      addr_r <= 10'h000;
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
      memLfsr[addr] <= wdata;
  end

  // Read data from memory
  //always @ (addr_r or rdata_r or re_r)
  //begin
  assign rdata = re_r ? memLfsr[addr_r] : rdata_r;
  //end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rdata_r <= 32'h2000_07ff;
    else
      rdata_r <= rdata;
  end

 endmodule
