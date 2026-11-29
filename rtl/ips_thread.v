`include "ips_defs.vh"
 module ips_thread #(
        parameter ETH = 0             // 1 = this thread has the Ethernet MAC
        ) (
   // input
        clk,                          // from top
        rst_n,                        // from top

        wr_ips_sel,                   // from ips_axi
        rd_ips_sel,                   // from ips_axi
        wr_reg_sel,                   // from ips_axi
        rd_reg_sel,                   // from ips_axi
        wr_en,                        // from ips_axi
        wr_be,                        // from ips_axi
        wr_addr,                      // from ips_axi
        wr_data,                      // from ips_axi
        rd_en,                        // from ips_axi
        rd_addr,                      // from ips_axi

        sdata_in,                     // from ips_iomux

        eth_crs_dv,                   // from ips_iomux, RMII
        eth_rxd,                      // from ips_iomux, RMII
        eth_rx_er,                    // from ips_iomux, RMII

   // output
        rd_ips_data,                  // to ips_axi
        rd_ips_rdy,                   // to ips_axi
        wr_ips_rdy,                   // to ips_axi
        rd_reg_data,                  // to ips_axi
        rd_reg_rdy,                   // to ips_axi
        wr_reg_rdy,                   // to ips_axi

        sdata_out,                    // to ips_iomux
        sdatao_oe_n,                  // to ips_iomux
        sdatai_oe_n,                  // to ips_iomux
        sclk_out,                     // to ips_iomux
        sclk_out_oe_n,                // to ips_iomux
        frame_out,                    // to ips_iomux
        frame_oe_n,                   // to ips_iomux
        ips_md,                       // to mode decode

        eth_ref_clk,                  // to ips_iomux, RMII
        eth_tx_en,                    // to ips_iomux, RMII
        eth_txd,                      // to ips_iomux, RMII

        tx_fifo_full,                 // to top
        tx_fifo_empty,                // to top
        rx_fifo_full,                 // to top
        rx_fifo_empty                 // to top
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // system clock
  input         rst_n;                // system reset

  input         wr_ips_sel;           // write block select for ips_seq
  input         rd_ips_sel;           // read block select for ips_seq
  input         wr_reg_sel;           // write block select for ips_regs
  input         rd_reg_sel;           // read block select for ips_regs
  input         wr_en;                // write enable
  input   [3:0] wr_be;                // write byte enable
  input   [7:0] wr_addr;              // write address
  input  [31:0] wr_data;              // write data
  input         rd_en;                // read enable
  input   [7:0] rd_addr;              // read address

  input         sdata_in;             // Serial data in from ips_iomux

  input         eth_crs_dv;           // RMII carrier sense / data valid
  input   [1:0] eth_rxd;              // RMII receive data
  input         eth_rx_er;            // RMII receive error

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] rd_ips_data;          // read data from ips_seq
  output        rd_ips_rdy;           // read block ready from ips_seq
  output        wr_ips_rdy;           // write block ready from ips_seq
  output [31:0] rd_reg_data;          // read data from ips_regs
  output        rd_reg_rdy;           // read block ready from ips_regs
  output        wr_reg_rdy;           // write block ready from ips_regs

  output        sdata_out;            // Serial data out
  output        sdatao_oe_n;          // Serial data out wire enable
  output        sdatai_oe_n;          // Serial data in wire enable
  output        sclk_out;             // Serial clock out
  output        sclk_out_oe_n;        // Serial clock out wire enable
  output        frame_out;            // Frame out
  output        frame_oe_n;           // Frame out wire enable
  output  [4:0] ips_md;               // Interface mode in which ips is func.

  output        eth_ref_clk;          // RMII 50 MHz reference clock
  output        eth_tx_en;            // RMII transmit enable
  output  [1:0] eth_txd;              // RMII transmit data

  output        tx_fifo_full;         // Transmit FIFO full
  output        tx_fifo_empty;        // Transmit FIFO empty
  output        rx_fifo_full;         // Receive FIFO full
  output        rx_fifo_empty;        // Receive FIFO empty

/*******************************************************************************
  wires
*******************************************************************************/
  logic         ips_bsy;              // IPS is busy
  logic         ips_irq;              // IPS interrupt request

  logic  [31:0] clkgen_div;           // Clock generator divider value
  logic  [31:0] tx_data;              // Data transmit value
  logic  [31:0] timer_val;            // Timer value
  logic   [7:0] rout_addr;            // Micro-Code routine address to be exec.
  logic         start_pulse;          // Start pulse for transaction
  logic   [1:0] shft_size;            // shift data size
  logic         lsbfirst;             // LSB data shifted out first
  logic         clk_pol;              // Serial clock polarity
  logic         shft_pol;             // Shift polarity
  logic         spi_slv_md;           // SPI slave mode
  logic         i2c_slv_md;           // I2C slave mode
  logic         i2c_addr_md;          // I2C address mode (7bit, 10bit)
  logic         uart_md;              // UART mode
  logic   [1:0] uart_wl;              // UART word length (5,6,7,8 bits)
  logic         uart_sbit;            // UART stop bits (1,1.5,2)
  logic         par_evn_odd;          // Parity even or odd
  logic         par_en;               // Parity enable
  logic         timer_mode;           // Timer mode (serial clock or PWM)
  logic         timer_rst;            // Timer reset
  logic         timer_en;             // Timer enable
  logic         wr_lock;              // Write lock from local bus
  logic         ld_clkgen;            // Load clock generator divider
  logic         clkgen_rst;           // Clock generation reset
  logic         shft_rst;             // Shift register reset
  logic   [7:0] uart_taddr;           // UART code xmt start addr
  logic   [7:0] usart_taddr;          // Synch. UART code xmt start addr
  logic   [7:0] ouart_taddr;          // Oversample UART code xmt start addr
  logic   [7:0] uart_raddr;           // UART code rcv start addr
  logic   [7:0] usart_raddr;          // Synch. UART code rcv start addr
  logic   [7:0] ouart_raddr;          // Oversample UART code rcv start addr
  logic   [7:0] spi_taddr;            // SPI code xmt start addr
  logic   [7:0] i2c_taddr;            // I2C UART code xmt start addr
  logic   [7:0] i2s_taddr;            // I2S UART code xmt start addr
  logic   [7:0] owi_taddr;            // OWI UART code xmt start addr
  logic   [7:0] prop_taddr;           // Proprietary UART code xmt start addr
  logic   [7:0] spi_raddr;            // SPI code rcv start addr
  logic   [7:0] i2c_raddr;            // I2C UART code rcv start addr
  logic   [7:0] i2s_raddr;            // I2S UART code rcv start addr
  logic   [7:0] owi_raddr;            // OWI UART code rcv start addr
  logic   [7:0] prop_raddr;           // Proprietary UART code rcv start addr

  logic         rx_sdone;             // Receive shift done
  logic  [31:0] rx_data;              // Receive data
  logic         rx_load;              // Receive load
  logic         tx_sdone;             // Transmit shift done
  logic         tx_load;              // Transmit load

  logic         sclk_pul;             // Serial clock pulse
  logic         rxtx_pos;             // Receive/Transmit positive edge
  logic         rxtx_neg;             // Receive/Transmit negative edge
  logic         tx_en;                // Transmit shift register enable
  logic         rx_en;                // Receive shift register enable
  logic         clkgen_en;            // Clock generator enable

  logic  [31:0] tx_fifo_data;         // Transmit FIFO head to ips_txshft
  logic         tx_shft_load;         // Load ips_txshft from transmit FIFO
  logic         tx_shft_busy;         // ips_txshft holds a word being sent
  logic         tx_shft_en;           // Transmit shift enable
  logic  [31:0] rx_fifo_data;         // Receive FIFO head to ips_regs
  logic         rx_push;              // Push received word into receive FIFO
  logic         rx_pop;               // DATAR read pops receive FIFO
  logic   [5:0] wr_reg_addr;          // Register write address
  logic   [5:0] rd_reg_addr;          // Register read address
  logic  [31:0] regs_rd_data;         // Read data from ips_regs
  logic  [31:0] eth_rd_data;          // Read data from ips_eth
  logic         eth_rd_hit;           // Last register read was an ETH reg.
  logic         eth_tx_done;          // Ethernet frame sent
  logic         eth_rx_done;          // Ethernet frame received
  logic         i2c_md;               // Thread is an I2C master
  logic         spi_md;               // Thread is an SPI master
  logic         sclk_gen;             // Clock generator output
  logic         stat_hit;             // Last register read was STAT
  logic         tx_rs_q;              // Word in ips_txshft has DATAT[9] set
  logic         lc_txe;               // Level: nothing left to send
  logic         lc_nack;              // Level: last I2C ACK bit was 1
  logic         lc_rxl;               // Level: serial input low
  logic   [1:0] sdin_sync;            // sdata_in synchroniser
  logic         rx_sdata;             // Serial data to ips_rxshft
  logic         lc_rstn;              // Level: next byte wants repeated START
  logic   [7:0] lvl_cond;             // Level conditions to ips_seq
  logic  [31:0] stat_data;            // STAT read data

/*******************************************************************************
  I2C master mode: the shift registers use a 9-bit frame (data + ACK)
*******************************************************************************/
  assign i2c_md = (ips_md == `IPS_MD_I2C_MSTR);

/*******************************************************************************
  SPI master mode: 8-bit frames, transmit and receive on opposite edges.
  The clock generator always idles high; CFG clk_pol is CPOL, so the SCK
  pin is inverted when clk_pol = 0 (idle low). CFG shft_pol is CPHA.
*******************************************************************************/
  assign spi_md   = (ips_md == `IPS_MD_SPI_MSTR);
  assign sclk_out = (spi_md & ~clk_pol) ? ~sclk_gen : sclk_gen;

/*******************************************************************************
  Register address: bits [7:5] of the bus address pick the thread (decoded
  in ips.v), bits [4:0] the register.
*******************************************************************************/
  assign wr_reg_addr = {1'b0, wr_addr[4:0]};
  assign rd_reg_addr = {1'b0, rd_addr[4:0]};

/*******************************************************************************
  Transmit and receive FIFOs. The Ethernet thread (ETH = 1) has none: its
  MAC has its own frame buffers, and its serial engine (MDIO) works one
  word at a time: a DATAT write loads the transmit shift register directly
  and DATAR returns the last word received.
*******************************************************************************/
  // rx_data is registered on rx_sdone, so push one cycle later
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rx_push <= 1'b0;
    else
      rx_push <= rx_sdone;
  end

  assign rx_pop = rd_en & rd_reg_sel & (rd_reg_addr == `DATAR);

  generate
    if (!ETH)
    begin : g_fifo
    /*******************************************************************************
      IPS Transmit FIFO: a DATAT write pushes the word. The head is loaded into
      ips_txshft whenever the shift register is free.
    *******************************************************************************/
      ips_fifo ips_tx_fifo (
       // inputs
            .clk              (clk),              // from top
            .rst_n            (rst_n),            // from top

            .flush            (shft_rst),         // from ips_regs
            .push             (tx_load),          // from ips_regs
            .wdata            (tx_data),          // from ips_regs
            .pop              (tx_shft_load),     // from transmit load control

       // outputs
            .rdata            (tx_fifo_data),     // to ips_txshft
            .full             (tx_fifo_full),     // to top
            .empty            (tx_fifo_empty)     // to top
            );

      // Load the next word once the previous one has been shifted out
      assign tx_shft_load = ~tx_fifo_empty & ~tx_shft_busy;

      always @ (posedge clk or negedge rst_n)
      begin
        if (~rst_n)
          tx_shft_busy <= 1'b0;
        else if (shft_rst)
          tx_shft_busy <= 1'b0;
        else if (tx_shft_load)
          tx_shft_busy <= 1'b1;
        else if (tx_sdone)
          tx_shft_busy <= 1'b0;
      end

    /*******************************************************************************
      IPS Receive FIFO: a completed receive word is pushed. A DATAR read returns
      the head and pops it.
    *******************************************************************************/
      ips_fifo ips_rx_fifo (
       // inputs
            .clk              (clk),              // from top
            .rst_n            (rst_n),            // from top

            .flush            (shft_rst),         // from ips_regs
            .push             (rx_push),          // from ips_rxshft
            .wdata            (rx_data),          // from ips_rxshft
            .pop              (rx_pop),           // from ips_axi

       // outputs
            .rdata            (rx_fifo_data),     // to ips_regs
            .full             (rx_fifo_full),     // to top
            .empty            (rx_fifo_empty)     // to top
            );
    end
    else
    begin : g_no_fifo
      assign tx_fifo_data  = tx_data;     // DATAT straight to ips_txshft
      assign tx_shft_load  = tx_load;
      assign tx_fifo_full  = 1'b0;
      assign tx_fifo_empty = 1'b1;
      assign tx_shft_busy  = 1'b0;
      assign rx_fifo_data  = rx_data;     // DATAR = last word received
      assign rx_fifo_full  = 1'b0;
      assign rx_fifo_empty = 1'b1;
    end
  endgenerate

/*******************************************************************************
  Level conditions for the micro-code (selected by bits 3:0 of a CMPI or
  JUMPC word):
    TXE  : nothing left to send (TX FIFO empty, shift register free)
    NACK : the ACK bit of the last I2C byte was 1 (DATAR[8])
    RSTN : the next byte to send has DATAT[9] set (repeated START first);
           taken from the shift register once loaded, else the FIFO head
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      tx_rs_q <= 1'b0;
    else if (shft_rst)
      tx_rs_q <= 1'b0;
    else if (tx_shft_load)
      tx_rs_q <= tx_fifo_data[9];
  end

  assign lc_txe   = tx_fifo_empty & ~tx_shft_busy;
  assign lc_nack  = rx_data[8];
  assign lc_rstn  = tx_shft_busy ? tx_rs_q : (~tx_fifo_empty & tx_fifo_data[9]);
  // RXL: the serial input is low (UART start bit), after 2 flip-flops
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      sdin_sync <= 2'b11;
    else
      sdin_sync <= {sdin_sync[0], sdata_in};
  end

  assign lc_rxl   = ~sdin_sync[1];
  assign lvl_cond = {3'h0, lc_rxl, lc_rstn, lc_nack, lc_txe, 1'b0};

  // UART receive samples the synchronised input, the same one RXL looks at
  assign rx_sdata = uart_md ? sdin_sync[1] : sdata_in;

/*******************************************************************************
  IPS Sequencer
*******************************************************************************/
  ips_seq ips_seq (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .wr_lock          (wr_lock),          // from ips_regs
        .start_pulse      (start_pulse),      // from ips_regs
        .start_addr       (rout_addr),        // from ips_regs
        .timer_val        (timer_val),        // from ips_regs
        .sclk_pul         (sclk_pul),         // from ips_clkgen
        .wr_ips_sel       (wr_ips_sel),       // from ips_axi
        .rd_ips_sel       (rd_ips_sel),       // from ips_axi
        .wr_addr          (wr_addr),          // from ips_axi
        .wr_en            (wr_en),            // from ips_axi
        .wr_be            (wr_be),            // from ips_axi
        .wr_data          (wr_data),          // from ips_axi
        .rd_en            (rd_en),            // from ips_axi
        .rd_addr          (rd_addr),          // from ips_axi
        .rx_sdone         (rx_sdone | eth_rx_done), // from ips_rxshft, ips_eth
        .tx_sdone         (tx_sdone | eth_tx_done), // from ips_txshft, ips_eth
        .tx_shft_en       (rxtx_pos),         // from ips_txshft
        .lvl_cond         (lvl_cond),         // from level conditions

   // outputs
        .rd_data          (rd_ips_data),      // to ips_axi
        .rd_ips_rdy       (rd_ips_rdy),       // to ips_axi
        .wr_ips_rdy       (wr_ips_rdy),       // to ips_axi
        .tx_en            (tx_en),            // to ips_txshft
        .rx_en            (rx_en),            // to ips_rxshft
        .clkgen_en        (clkgen_en),        // to ips_clkgen
        .sdatai_oe_n      (sdatai_oe_n),      // to serial device
        .sdatao_oe_n      (sdatao_oe_n),      // to serial device
        .sclk_out_oe_n    (sclk_out_oe_n),    // to serial device
        .frame_out        (frame_out),        // to serial device
        .frame_oe_n       (frame_oe_n),       // to serial device
        .ips_bsy          (ips_bsy),          // to ips_regs
        .ips_irq          (ips_irq)           // to ips_regs
        );

/*******************************************************************************
  IPS Clock Generator
*******************************************************************************/
  ips_clkgen ips_clkgen (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .clkgen_en        (clkgen_en),        // from ips_seq
        .clkgen_pol       (clk_pol),          // from ips_regs
        .clkgen_rst       (clkgen_rst),       // from ips_regs
        .clkgen_div       (clkgen_div),       // from ips_regs
        .ld_clkgen        (ld_clkgen),        // from ips_regs

   // outputs
        .sclk             (sclk_gen),         // to SCK pin logic
        .sclk_pul         (sclk_pul),         // to ips_seq
        .rxtx_pos         (rxtx_pos),         // to ips_tx_shft ips_rx_shft
        .rxtx_neg         (rxtx_neg)          // to ips_tx_shft, ips_rx_shft
        );

/*******************************************************************************
  IPS Transmit shift register
*******************************************************************************/
  ips_txshft ips_txshft (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .load             (tx_shft_load), //(tx_load),//    // from transmit load control
        .tx_en            (tx_en),            // from ips_seq
        .shft_size        (shft_size),        // from ips_regs
        .clk_pol          (clk_pol),          // from ips_regs
        .lsbfirst         (lsbfirst),         // from ips_regs
        .tx_clkedge       (shft_pol),         // from ips_regs
        .tx_rst           (shft_rst),         // from ips_regs
        .uart_md          (uart_md),          // from ips_regs
        .uart_wl          (uart_wl),          // from ips_regs
        .uart_sbit        (uart_sbit),        // from ips_regs
        .par_en           (par_en),           // from ips_regs
        .par_evn_odd      (par_evn_odd),      // from ips_regs
        .i2c_md           (i2c_md),           // from mode decode
        .spi_md           (spi_md),           // from mode decode
        .tx_data          (tx_fifo_data),  //(tx_data),//   // from ips_tx_fifo
        .tx_posedge       (rxtx_pos),         // from ips_clkgen
        .tx_negedge       (rxtx_neg),         // from ips_clkgen

   // outputs
        .tx_sdone         (tx_sdone),         // to ips_seq
        .sdata_out        (sdata_out)         // to iocell
        );

/*******************************************************************************
  IPS Receive shift register
*******************************************************************************/
  ips_rxshft ips_rxshft (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .load             (rx_load),          // from ips_seq
        .rx_en            (rx_en),            // from ips_seq
        .shft_size        (shft_size),        // from ips_regs
        .clk_pol          (clk_pol),          // from ips_regs
        .lsbfirst         (lsbfirst),         // from ips_regs
        .rx_clkedge       (shft_pol),         // from ips_regs
        .rx_rst           (shft_rst),         // from ips_regs
        .uart_md          (uart_md),          // from ips_regs
        .uart_wl          (uart_wl),          // from ips_regs
        .uart_sbit        (uart_sbit),        // from ips_regs
        .par_en           (par_en),           // from ips_regs
        .par_evn_odd      (par_evn_odd),      // from ips_regs
        .clkgen_div       (clkgen_div),       // from ips_regs, UART bit timing
        .i2c_md           (i2c_md),           // from mode decode
        .spi_md           (spi_md),           // from mode decode
        .sdata_in         (rx_sdata),         // from ips_iomux (UART: synchronised)
        .rx_posedge       (rxtx_pos),         // from ips_clkgen
        .rx_negedge       (rxtx_neg),         // from ips_clkgen

   // outputs
        .rx_sdone         (rx_sdone),         // to ips_seq
        .rx_data          (rx_data)           // to ips_rx_fifo
        );

/*******************************************************************************
  IPS registers block
*******************************************************************************/
  ips_regs ips_regs (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .wr_reg_sel       (wr_reg_sel),       // from ips_axi
        .wr_en            (wr_en),            // from ips_axi
        .wr_be            (wr_be),            // from ips_axi
        .wr_data          (wr_data),          // from ips_axi
        .wr_addr          (wr_reg_addr),      // from ips_axi
        .rd_reg_sel       (rd_reg_sel),       // from ips_axi
        .rd_en            (rd_en),            // from ips_axi
        .rd_addr          (rd_reg_addr),      // from ips_axi
        .rxshft_data      (rx_fifo_data), //(rx_data),//     // from ips_rx_fifo

        .ips_bsy          (ips_bsy),          // from ips_seq
        .ips_irq          (ips_irq),          // from ips_seq

   // outputs
        .clkgen_div       (clkgen_div),       // to ips_clkgen
        .tx_data          (tx_data),          // to ips_txshft
        .timer_val        (timer_val),        // to ips_seq
        .rout_addr        (rout_addr),        // to ips_seq
        .ld_datat         (tx_load),          // to ips_tx_fifo
        .start_pulse      (start_pulse),      // to ips_seq
        .spi_slv_md       (spi_slv_md),       // to
        .i2c_slv_md       (i2c_slv_md),       // to
        .lsbfirst         (lsbfirst),         // to ips_txshft, ips_rxshft
        .clk_pol          (clk_pol),          // to ips_clkgen, ips_txshft, ips_rxshft
        .shft_pol         (shft_pol),         // to ips_txshft, ips_rxshft
        .shft_size        (shft_size),        // to ips_txshft, ips_rxshft
        .i2c_addr_md      (i2c_addr_md),      // to
        .uart_md          (uart_md),          // to
        .uart_wl          (uart_wl),          // to
        .uart_sbit        (uart_sbit),        // to
        .par_evn_odd      (par_evn_odd),      // to
        .par_en           (par_en),           // to
        .timer_mode       (timer_mode),       // to
        .timer_rst        (timer_rst),        // to
        .timer_en         (timer_en),         // to
        .wr_lock          (wr_lock),          // to ips_seq
        .ld_clkgen        (ld_clkgen),        // to ips_clkgen
        .clkgen_rst       (clkgen_rst),       // to ips_clkgen
        .shft_rst         (shft_rst),         // to ips_txshft, ips_rxshft
        .uart_taddr       (uart_taddr),       // to
        .usart_taddr      (usart_taddr),      // to
        .ouart_taddr      (ouart_taddr),      // to
        .uart_raddr       (uart_raddr),       // to
        .usart_raddr      (usart_raddr),      // to
        .ouart_raddr      (ouart_raddr),      // to
        .spi_taddr        (spi_taddr),        // to
        .i2c_taddr        (i2c_taddr),        // to
        .i2s_taddr        (i2s_taddr),        // to
        .owi_taddr        (owi_taddr),        // to
        .prop_taddr       (prop_taddr),       // to
        .spi_raddr        (spi_raddr),        // to
        .i2c_raddr        (i2c_raddr),        // to
        .i2s_raddr        (i2s_raddr),        // to
        .owi_raddr        (owi_raddr),        // to
        .prop_raddr       (prop_raddr),       // to
        .rx_load          (rx_load),          // to ips_rxshft
        .ips_md           (ips_md),           // to mode decode

        .wr_reg_rdy       (wr_reg_rdy),       // to ips_axi
        .rd_reg_rdy       (rd_reg_rdy),       // to ips_axi
        .rd_reg_data      (regs_rd_data)      // to register read mux
        );

/*******************************************************************************
  Register read mux: Ethernet registers come from ips_eth
*******************************************************************************/
  assign rd_reg_data = eth_rd_hit ? eth_rd_data :
                       stat_hit   ? stat_data   : regs_rd_data;

/*******************************************************************************
  STAT register (read only): [0] routine running (micro-code BSY),
  [2] transmit FIFO empty, [3] transmit FIFO full, [4] receive FIFO empty,
  [5] receive FIFO full. Registered on rd_en, like ips_regs.
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      stat_hit  <= 1'b0;
      stat_data <= 32'h0;
    end
    else if (rd_en & rd_reg_sel)
    begin
      stat_hit  <= (rd_reg_addr == `STAT);
      stat_data <= {26'h0, rx_fifo_full, rx_fifo_empty, tx_fifo_full,
                    tx_fifo_empty, 1'b0, ips_bsy};
    end
  end

/*******************************************************************************
  Ethernet MAC (thread with ETH = 1 only). Transmit is started by the TXS_EN
  micro-code bit and reports done on TXS_DN; receive runs on its own and
  pulses RXS_DN for each frame it keeps.
*******************************************************************************/
  generate
    if (ETH)
    begin : g_eth
      ips_eth ips_eth (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top
        .wr_reg_sel       (wr_reg_sel),       // from ips_axi
        .wr_en            (wr_en),            // from ips_axi
        .wr_addr          (wr_addr[4:0]),     // from ips_axi
        .wr_data          (wr_data),          // from ips_axi
        .rd_reg_sel       (rd_reg_sel),       // from ips_axi
        .rd_en            (rd_en),            // from ips_axi
        .rd_addr          (rd_addr[4:0]),     // from ips_axi
        .tx_start         (tx_en),            // from ips_seq
        .seq_bsy          (ips_bsy),          // from ips_seq
        .crs_dv           (eth_crs_dv),       // from ips_iomux
        .rxd              (eth_rxd),          // from ips_iomux
        .rx_er            (eth_rx_er),        // from ips_iomux
   // outputs
        .rd_data          (eth_rd_data),      // to register read mux
        .rd_hit           (eth_rd_hit),       // to register read mux
        .tx_done          (eth_tx_done),      // to ips_seq
        .rx_done          (eth_rx_done),      // to ips_seq
        .ref_clk          (eth_ref_clk),      // to ips_iomux
        .tx_en            (eth_tx_en),        // to ips_iomux
        .txd              (eth_txd)           // to ips_iomux
        );
    end
    else
    begin : g_no_eth
      assign eth_rd_data = 32'h0;
      assign eth_rd_hit  = 1'b0;
      assign eth_tx_done = 1'b0;
      assign eth_rx_done = 1'b0;
      assign eth_ref_clk = 1'b0;
      assign eth_tx_en   = 1'b0;
      assign eth_txd     = 2'b00;
    end
  endgenerate

 endmodule
