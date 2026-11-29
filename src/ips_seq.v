 module ips_seq (
   // input
        clk,                          // from top
        rst_n,                        // from top

        wr_lock,                      // from ips_regs
        start_pulse,                  // from ips_regs
        start_addr,                   // from ips_regs
        timer_val,                    // from ips_regs
        sclk_pul,                     // from ips_clkgen
        wr_ips_sel,                   // from ips_axi
        wr_addr,                      // from ips_axi
        wr_en,                        // from ips_axi
        wr_be,                        // from ips_axi
        wr_data,                      // from ips_axi
        rd_ips_sel,                   // from ips_axi
        rd_addr,                      // from ips_axi
        rd_en,                        // from ips_axi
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

        sdatai_oe_n,                  // to serial device
        sdatao_oe_n,                  // to serial device
        sclk_out_oe_n,                // to serial device
        frame_out,                    // to serial device
        frame_oe_n,                   // to serial device
        ips_bsy,                      // to ips_regs
        ips_irq                       // to ips_regs
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // system clock
  input         rst_n;                // system reset

  input         sclk_pul;             // Serial clock pulse
  input         wr_ips_sel;           // Write Block select from ips_axi
  input   [7:0] wr_addr;              // Write Address from ips_axi
  input   [3:0] wr_be;                // Write byte enable from ips_axi
  input         wr_en;                // Write enable from ips_axi
  input  [31:0] wr_data;              // Write data from ips_axi
  input         rd_ips_sel;           // Read Block select from ips_axi
  input         rd_en;                // Read enable from ips_axi
  input   [7:0] rd_addr;              // Read Address from ips_axi
  input         wr_lock;              // Write lock from ips_regs
  input         start_pulse;          // Start pulse for transaction
  input  [31:0] timer_val;            // Timer value
  input   [7:0] start_addr;           // Opcode start address
  input         rx_sdone;             // Receive shift register done
  input         tx_sdone;             // Transmit shift register done
  input         tx_shft_en;           // Transmit shift register enable
  input   [7:0] lvl_cond;             // Level conditions, by IFCO select

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] rd_data;              // Read data to ips_axi
  output        rd_ips_rdy;           // Read Data ready to ips_axi
  output        wr_ips_rdy;           // Write Data ready to ips_axi
  output        tx_en;                // Transmit shift register enable
  output        rx_en;                // Receive shift register enable
  output        clkgen_en;            // Clock generator enable

  output        sdatai_oe_n;          // Serial data in output enable to top
  output        sdatao_oe_n;          // Serial data out output enable to top
  output        sclk_out_oe_n;        // Serial clock out output enable to top
  output        frame_out;            // Frame out to top
  output        frame_oe_n;           // Frame out output enable to top
  output        ips_bsy;              // Sequencer busy
  output        ips_irq;              // Sequencer interrupt request bit

/*******************************************************************************
  wires
*******************************************************************************/
  logic  [31:0] rd_data;              // Read data to ips_axi
  logic         rd_ips_rdy;           // Read Data ready to ips_axi
  logic         wr_ips_rdy;           // Write Data ready to ips_axi
  logic         tx_en;                // Transmit shift register enable
  logic         rx_en;                // Receive shift register enable
  logic         clkgen_en;            // Clock generator enable

  logic  [31:0] ram_rdata;            // RAM Read data
  logic   [7:0] ram_addr;             // RAM address
  logic         ram_we;               // RAM write enable
  logic         ram_re;               // RAM read enable
  logic         sdatai_oe_n;          // Serial data in output enable
  logic         sdatao_oe_n;          // Serial data out output enable
  logic         sclk_out_oe_n;        // Serial clock output enable
  logic         frame_out;            // Serial frame out
  logic         frame_oe_n;           // Serial frame output enable
  logic         timer_ld;             // Timer load
  logic         timer_tc;             // Timer terminal count
  logic         ips_bsy;              // Sequencer busy
  logic         ips_irq;              // Sequencer interrupt request bit

/*******************************************************************************
  IPS RAM
*******************************************************************************/
  ips_ram ips_ram (
    // inputs
        .clk              (clk),               // from top
        .rst_n            (rst_n),             // from top
        .addr             (ram_addr),          // from ram controller
        .wdata            (wr_data),           // from AXI controller
        .we               (ram_we),            // from ram controller
        .re               (ram_re),            // from ram controller

    // outputs
        .rdata            (ram_rdata)          // to ram controller
        );

/*******************************************************************************
  RAM Controller
*******************************************************************************/
  ips_ram_ctrl ips_ram_ctrl (
    // inputs
        .clk              (clk),               // from top
        .rst_n            (rst_n),             // from top
        .wr_ips_sel       (wr_ips_sel),        // from ips_axi
        .wr_addr          (wr_addr),           // from ips_axi
        .wr_en            (wr_en),             // from ips_axi
        .rd_ips_sel       (rd_ips_sel),        // from ips_axi
        .rd_addr          (rd_addr),           // from ips_axi
        .rd_en            (rd_en),             // from ips_axi
        .wr_lock          (wr_lock),           // from ips_regs
        .start_pulse      (start_pulse),       // from ips_regs
        .start_addr       (start_addr),        // from ips_regs
        .ram_rdata        (ram_rdata),         // from ips_ram
        .timer_tc         (timer_tc),          // from ips_timer
        .sclk_pul         (sclk_pul),          // from ips_clkgen
        .rx_sdone         (rx_sdone),          // from ips_rxshft
        .tx_sdone         (tx_sdone),          // from ips_txshft
        .tx_shft_en       (tx_shft_en),        // from ips_txshft
        .lvl_cond         (lvl_cond),          // from ips_thread

    // outputs
        .rd_data          (rd_data),           // to ips_axi
        .rd_ips_rdy       (rd_ips_rdy),        // to ips_axi
        .wr_ips_rdy       (wr_ips_rdy),        // to ips_axi
        .tx_en            (tx_en),             // to ips_txshft
        .rx_en            (rx_en),             // to ips_rxshft
        .clkgen_en        (clkgen_en),         // to ips_clkgen
        .ram_addr         (ram_addr),          // to ips_ram
        .ram_we           (ram_we),            // to ips_ram
        .ram_re           (ram_re),            // to ips_ram
        .sdatai_oe_n      (sdatai_oe_n),       // to top
        .sdatao_oe_n      (sdatao_oe_n),       // to top
        .sclk_out_oe_n    (sclk_out_oe_n),     // to top
        .frame_out        (frame_out),         // to top
        .frame_oe_n       (frame_oe_n),        // to top
        .timer_ld         (timer_ld),          // to ips_timer
        .ips_bsy          (ips_bsy),           // to ips_regs
        .ips_irq          (ips_irq)            // to ips_regs
        );

/*******************************************************************************
  Timer
*******************************************************************************/
  ips_timer ips_timer (
    // inputs
        .clk              (clk),               // from top
        .rst_n            (rst_n),             // from top
        .timer_ld         (timer_ld),          // from ips_ram_ctrl
        .timer_val        (timer_val),         // from ips_regs

    // outputs
        .timer_tc         (timer_tc)           // to ips_ram_ctrl
        );

 endmodule
