 module ips_timer (
   // input
        clk,                          // from top
        rst_n,                        // from top

        timer_ld,                     // from ips_ram_ctrl
        timer_val,                    // from ips_regs

   // output
        timer_tc                      // to ips_ram_ctrl
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input         timer_ld;             // Timer load
  input  [31:0] timer_val;            // Timer value

/*******************************************************************************
  outputs
*******************************************************************************/
  output        timer_tc;             // Timer terminal count

/*******************************************************************************
  wires
*******************************************************************************/
  logic         timer_tc;             // Timer terminal count

  logic  [31:0] timer_cnt;            // Timer count
  logic         timer_en;             // Timer enable

/*******************************************************************************
  IPS Timer
*******************************************************************************/
  // Counter for counting the timer value
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      timer_cnt <= 32'hffff_ffff;
    else if (timer_tc)
      timer_cnt <= 32'hffff_ffff;
    else if (timer_ld)
      timer_cnt <= timer_val;
    else if (timer_en)
      timer_cnt <= timer_cnt - 1'b1;
  end

  // Timer enable signal
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      timer_en <= 1'b0;
    else if ((timer_cnt == 32'h0000_0001) | timer_tc)
      timer_en <= 1'b0;
    else if (timer_ld)
      timer_en <= 1'b1;
  end

  // Terminal count
  assign timer_tc = timer_cnt == (32'h0000_0000);

 endmodule
