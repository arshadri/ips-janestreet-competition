  `include "ips_defs.vh"
 module ips_ram_ctrl (
   // input
        clk,                          // from top
        rst_n,                        // from top

        wr_ips_sel,                   // from ips_axi
        wr_addr,                      // from ips_axi
        wr_en,                        // from ips_axi
        rd_ips_sel,                   // from ips_axi
        rd_addr,                      // from ips_axi
        rd_en,                        // from ips_axi
        wr_lock,                      // from ips_regs
        start_addr,                   // from ips_regs
        start_pulse,                  // from ips_regs
        ram_rdata,                    // from ips_ram
        timer_tc,                     // from ips_timer
        sclk_pul,                     // from ips_clkgen
        rx_sdone,                     // from ips_rxshft
        tx_sdone,                     // from ips_txshft
        tx_shft_en,                   // from ips_txshft
        lvl_cond,                     // from ips_thread

   // output
        rd_data,                      // to ips_axi
        rd_ips_rdy,                   // to ips_axi
        wr_ips_rdy,                   // to ips_axi
        tx_en,                        // to ips_txshft
        rx_en,                        // to ips_rxshft
        clkgen_en,                    // to ips_clkgen

        ram_addr,                     // to ips_ram
        ram_we,                       // to ips_ram
        ram_re,                       // to ips_ram
        sdatai_oe_n,                  // to top
        sdatao_oe_n,                  // to top
        sclk_out_oe_n,                // to top
        frame_out,                    // to top
        frame_oe_n,                   // to top
        timer_ld,                     // to ips_timer
        ips_bsy,                      // to ips_regs
        ips_irq                       // to ips_regs
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input         wr_ips_sel;           // AXI write sequencer select
  input   [7:0] wr_addr;              // AXI write sequencer address
  input         wr_en;                // AXI sequencer write enable
  input         rd_ips_sel;           // AXI read sequencer select
  input   [7:0] rd_addr;              // AXI read sequencer address
  input         rd_en;                // AXI sequencer read enable
  input         wr_lock;              // Write lock bit
  input         start_pulse;          // Start pulse for transaction
  input   [7:0] start_addr;           // Opcode start address
  input         timer_tc;             // Timer terminal count
  input  [31:0] ram_rdata;            // RAM read data
  input         sclk_pul;             // Serial clock pulse
  input         rx_sdone;             // Receive shift register done
  input         tx_sdone;             // Transmit shift register done
  input         tx_shft_en;           // Transmit shift enable
  input   [7:0] lvl_cond;             // Level conditions, by select value

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] rd_data;              // Read data to ips_axi
  output        rd_ips_rdy;           // Read Data ready to ips_axi
  output        wr_ips_rdy;           // Write Data ready to ips_axi
  output        tx_en;                // Transmit shift register enable
  output        rx_en;                // Receive shift register enable
  output        clkgen_en;            // Clock generator enable
  output  [7:0] ram_addr;             // RAM address
  output        ram_we;               // RAM write enable
  output        ram_re;               // RAM read enable
  output        sdatai_oe_n;          // Serial data in output enable
  output        sdatao_oe_n;          // Serial data out output enable
  output        sclk_out_oe_n;        // Serial clock output enable
  output        frame_out;            // Serial frame out
  output        frame_oe_n;           // Serial frame output enable
  output        timer_ld;             // Timer load
  output        ips_bsy;              // Sequencer busy
  output        ips_irq;              // Sequencer interrupt request bit

/*******************************************************************************
  wires
*******************************************************************************/
  logic  [31:0] rd_data;              // Read data to ips_axi
  logic         tx_en;                // Transmit shift register enable
  logic         rx_en;                // Receive shift register enable
  logic         clkgen_en;            // Clock generator enable
  logic         ram_we;               // RAM write enable
  logic         ram_re;               // RAM read enable
  logic         timer_ld;             // Timer load
  logic         nop;                  // NOP opcode decode
  logic         samp;                 // Sample opcode decode
  logic         cmpi;                 // Compare increment opcode decode
  logic         jump;                 // Jump opcode decode
  logic         jumpc;                // Jump conditional opcode decode
  logic         clk_match;            // Clock input match
  logic         tc_match;             // Timer terminal count match
  logic         ram_addr_en;          // RAM address enable
  logic         cond;                 // A selected flag matches
  logic         jumpc_taken;          // JUMPC condition true: jump
  logic         tx_done;              // Transmit done
  logic         rx_done;              // Receive done

  logic         rd_ips_rdy1;          // Read Data ready early
  logic         rd_ips_rdy;           // Read Data ready to ips_axi
  logic         wr_ips_rdy1;          // Write Data ready early
  logic         wr_ips_rdy;           // Write ready to ips_axi
  logic   [7:0] ram_addr;             // RAM address
  logic         sdatai_oe_n;          // Serial data in wire enable
  logic         sdatao_oe_n;          // Serial data out wire enable
  logic         sclk_out_oe_n;        // Serial clock wire enable
  logic         frame_out;            // Serial frame out
  logic         frame_oe_n;           // Serial frame wire enable
  logic   [7:0] ram_addr_inc;         // Incremented RAM address
  logic   [2:0] opcode;               // Opcode
  logic         ips_bsy;              // Sequencer busy
  logic         ips_irq;              // Sequencer interrupt request bit
  logic   [7:0] ram_addr_p;
  logic         tx_shft_en_i;         // Transmit shift register enable int.
  logic   [2:0] lvl_sel;              // Level condition select
  logic         lvl_match;            // Selected level condition holds

/*******************************************************************************
  IPS RAM Controller
*******************************************************************************/
  // Generate RAM read and write signals
  assign ram_we = ~wr_lock & wr_ips_sel & wr_en;
  assign ram_re = ~wr_lock & rd_ips_sel & rd_en | wr_lock;

  // Register the RAM read data contents
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      opcode <= 3'h0;
    end
    else
    begin
      opcode <= ram_rdata[`IPS_OPC_BITS];
    end
  end

  // Register the outputs going to the iocell
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      sdatai_oe_n <= 1'b1;
      sdatao_oe_n <= 1'b1;
      sclk_out_oe_n <= 1'b1;
      frame_out <= 1'b1;
      frame_oe_n <= 1'b1;
      ips_bsy <= 1'b0;
      ips_irq <= 1'b0;
    end
    else
    begin
      sdatai_oe_n <= ram_rdata[`IPS_SDIE_BIT];
      sdatao_oe_n <= ram_rdata[`IPS_SDOE_BIT];
      sclk_out_oe_n <= ram_rdata[`IPS_SCLKOE_BIT];
      frame_out <= ram_rdata[`IPS_SFRM_BIT];
      frame_oe_n <= ram_rdata[`IPS_SFRMOE_BIT];
      ips_bsy <= ram_rdata[`IPS_BSY_BIT];
      ips_irq <= ram_rdata[`IPS_IRQ_BIT];
    end
  end

  // Outputs going to internal blocks
  assign tx_en = ram_rdata[`IPS_TXS_EN_BIT];
  assign rx_en = ram_rdata[`IPS_RXS_EN_BIT];
  assign clkgen_en = ram_rdata[`IPS_CLKGEN_EN_BIT];
  assign timer_ld = ram_rdata[`IPS_LDTIM_BIT];

  // RAM address generation and incrementing logic.
  //   NOP   : next word
  //   CMPI  : wait until one of the selected flags matches, then next word
  //   JUMP  : JADDR
  //   JUMPC : JADDR if one of the selected flags matches this clock,
  //           otherwise the next word
  // Input flags: CLKPL, TCTIM, TXS_DN, RXS_DN, TXS_SEN (one-clock pulses),
  // plus the level condition selected by bits 3:0 (see ips_defs.vh)
  assign lvl_sel     = ram_rdata[`IPS_LC_INV_BIT-1:0];
  assign lvl_match   = (lvl_sel != `IPS_LC_NONE) &
                       (lvl_cond[lvl_sel] ^ ram_rdata[`IPS_LC_INV_BIT]);
  assign cond        = clk_match | tc_match | tx_done | rx_done | tx_shft_en_i |
                       lvl_match;
  assign jumpc_taken = jumpc & cond;
  assign ram_addr_en = nop | (cmpi & cond) | (jumpc & ~cond);
                       //samp & (clk_match | tc_match) |

  always @ (*)
  begin
    if (start_pulse)
      ram_addr_p = start_addr;
    else if (jump | jumpc_taken)
      ram_addr_p = ram_rdata[`IPS_JADDR_BITS];
    else if (ram_addr_en)
      ram_addr_p = ram_addr_inc + 1'b1;
    else
      ram_addr_p = ram_addr_inc;
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ram_addr_inc <= 8'h00;
    else
      ram_addr_inc <= ram_addr_p;
  end
/*
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ram_addr_inc <= 8'h00;
    else if (start_pulse)
      ram_addr_inc <= start_addr;
    else if (jump | jumpc)
      ram_addr_inc <= ram_rdata[`IPS_JADDR_BITS];
    else if (ram_addr_en)
      ram_addr_inc <= ram_addr + 1'b1;
  end
  */
  // RAM address: the sequencer's next address while it runs (wr_lock = 1;
  // start, jump, next word or hold, all in ram_addr_p), the CPU address
  // otherwise. A jump reads its own JADDR, so the word before a jump no
  // longer needs to repeat the target in its JADDR field.
  always @ (*)
  begin
    if (wr_lock)
      ram_addr = ram_addr_p;
    else
      ram_addr = wr_addr;
  end

  // Opcode decode
  assign nop   = (ram_rdata[`IPS_OPC_BITS] == `IPS_NOP);
  assign samp  = (ram_rdata[`IPS_OPC_BITS] == `IPS_SAMP);
  assign cmpi  = (ram_rdata[`IPS_OPC_BITS] == `IPS_CMPI);
  assign jump  = (ram_rdata[`IPS_OPC_BITS] == `IPS_JUMP);
  assign jumpc = (ram_rdata[`IPS_OPC_BITS] == `IPS_JUMPC);

  // Input flag matching
  assign clk_match = (ram_rdata[`IPS_CLKPL_BIT] & sclk_pul);
  assign tc_match  = (ram_rdata[`IPS_TCTIM_BIT] & timer_tc);
  assign rx_done   = (ram_rdata[`IPS_RXS_DN_BIT] & rx_sdone);
  assign tx_done   = (ram_rdata[`IPS_TXS_DN_BIT] & tx_sdone);
  assign tx_shft_en_i   = (ram_rdata[`IPS_TXS_SEN_BIT] & tx_shft_en);

/*******************************************************************************
  RAM read data
*******************************************************************************/
  assign rd_data = ram_rdata;

/*******************************************************************************
  Ready generation logic
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rd_ips_rdy1 <= 1'b0;
      rd_ips_rdy <= 1'b0;
    end
    else
    begin
      rd_ips_rdy1   <= rd_en & rd_ips_sel;
      rd_ips_rdy   <= rd_en & rd_ips_sel;
      //rd_ips_rdy   <= rd_ips_rdy1;
    end
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      wr_ips_rdy1 <= 1'b0;
      wr_ips_rdy <= 1'b0;
    end
    else
    begin
      wr_ips_rdy1   <= wr_en & wr_ips_sel;
      wr_ips_rdy   <= wr_en & wr_ips_sel;
      //wr_ips_rdy    <= wr_ips_rdy1;
    end
  end

 endmodule
