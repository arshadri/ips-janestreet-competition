`include "ips_defs.vh"
 module ips (
   // input
        clk,                          // from top
        rst_n,                        // from top
        ale,                          // from top
        rw,                           // from top
        prog,                         // from top
        reg_sram,                     // from top
        gpi,                          // from top
        gpio_in,                      // from top, gpio pad level
   // output
        gpo,                          // to top
        gpio_out,                     // to top, gpio pad drive value
        gpio_oe                       // to top, gpio pad output enable
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // system clock
  input         rst_n;                // system reset

  input         ale;                  // Address latch enable
  input         rw;                   // Read=1, Write=0
  input         prog;                 // Program register or SRAM
  input         reg_sram;             // Program SRAM=1, register=0

  input   [3:0] gpi;                  // General inputs

/*******************************************************************************
  outputs
*******************************************************************************/
  output  [7:0] gpo;                  // General output

/*******************************************************************************
  gpio pad: no tri-states in the core, the pad drives gpio_out while gpio_oe
*******************************************************************************/
  input   [7:0] gpio_in;              // gpio pin level (A_D bus / protocols)
  output  [7:0] gpio_out;             // gpio drive value
  output  [7:0] gpio_oe;              // gpio output enable (1 = drive)

/*******************************************************************************
  parameters
*******************************************************************************/
  localparam    NTHR    = 4;          // Number of IPS threads
  localparam    ETH_THR = 3;          // Thread with the Ethernet MAC

/*******************************************************************************
  wires
*******************************************************************************/
  logic         wr_ips_sel;           // write block select to ips_seq
  logic         rd_ips_sel;           // read block select to ips_seq
  logic   [7:0] wr_addr;              // address to ips_seq
  logic   [7:0] rd_addr;              // address to ips_seq
  logic         wr_en;                // write enable to ips_seq
  logic         rd_en;                // read enable to ips_seq
  logic   [3:0] wr_be;                // write byte enable ips_seq
  logic  [31:0] wr_data;              // write data to ips_seq
  logic  [31:0] rd_ips_data;          // read data from ips_seq
  logic         wr_ips_rdy;           // write block ready for ips_seq
  logic         rd_ips_rdy;           // read block ready for ips_seq
  logic   [7:0] data_out;             // read data from ips_axi to gpio
  logic         ad_oe;                // A_D bus read data output enable

  logic         wr_reg_sel;           // write block select for ips_regs
  logic         rd_reg_sel;           // read block select for ips_regs
  logic         wr_reg_rdy;           // write block ready for ips_regs
  logic         rd_reg_rdy;           // read block ready for ips_regs
  logic  [31:0] rd_reg_data;          // read data from ips_regs

  logic         spi_en;               // SPI enable
  logic         spi_slv;              // SPI slave mode
  logic         spi_sdata_out;        // SPI data out
  logic         spi_sdatao_oe_n;      // SPI data out enable
  logic         spi_sdatai_oe_n;      // SPI data in enable
  logic         spi_sclk;             // SPI clock
  logic         i2c_en;               // I2C enable
  logic         i2c_slv;              // I2C slave mode
  logic         i2c_sdata_out;        // I2C data out
  logic         i2c_sdatao_oe_n;      // I2C data out enable
  logic         i2c_sclk;             // I2C clock
  logic         i2s_en;               // I2S/PCM enable
  logic         i2s_slv;              // I2S/PCM slave mode
  logic         i2s_sdata_out;        // I2S/PCM data out
  logic         i2s_sdatao_oe_n;      // I2S/PCM data out enable
  logic         i2s_sclk;             // I2S/PCM bit clock
  logic         i2s_frame;            // I2S/PCM frame
  logic         uart_en;              // UART enable
  logic         uart_sdata_out;       // UART data out
  logic         uart_sdatao_oe_n;     // UART data out enable
  logic         eth_en;               // Ethernet enable
  logic         usb_en;               // USB enable
  logic         spi_sdata_in;         // SPI data in from ips_iomux
  logic         i2c_sdata_in;         // I2C data in from ips_iomux
  logic         i2s_sdata_in;         // I2S/PCM data in from ips_iomux
  logic         uart_sdata_in;        // UART data in from ips_iomux
  logic         eth_crs_dv;           // RMII CRS_DV from ips_iomux
  logic   [1:0] eth_rx_d;             // RMII receive data from ips_iomux
  logic         eth_rx_er;            // RMII receive error from ips_iomux
  logic         eth_mdio_in;          // MDIO data in from ips_iomux

  // Per thread
  logic   [2:0] wr_thr;               // Thread addressed by a register write
  logic   [2:0] rd_thr;               // Thread addressed by a register read
  logic  [NTHR-1:0] t_wr_reg_sel;     // write register select per thread
  logic  [NTHR-1:0] t_rd_reg_sel;     // read register select per thread
  logic  [NTHR-1:0] t_rd_ips_sel;     // read SRAM select per thread
  logic  [NTHR-1:0] t_wr_reg_rdy;     // write register ready per thread
  logic  [NTHR-1:0] t_rd_reg_rdy;     // read register ready per thread
  logic  [NTHR-1:0] t_wr_ips_rdy;     // write SRAM ready per thread
  logic  [NTHR-1:0] t_rd_ips_rdy;     // read SRAM ready per thread
  logic      [31:0] t_rd_reg_data [0:NTHR-1]; // register read data per thread
  logic      [31:0] t_rd_ips_data [0:NTHR-1]; // SRAM read data per thread

  logic  [NTHR-1:0] t_sdata_in;       // Serial data in per thread
  logic  [NTHR-1:0] t_sdata_out;      // Serial data out per thread
  logic  [NTHR-1:0] t_sdatao_oe_n;    // Serial data out enable per thread
  logic  [NTHR-1:0] t_sdatai_oe_n;    // Serial data in enable per thread
  logic  [NTHR-1:0] t_sclk_out;       // Serial clock per thread
  logic  [NTHR-1:0] t_frame_out;      // Frame per thread
  logic  [NTHR-1:0] t_frame_oe_n;     // Frame enable per thread
  logic       [4:0] t_ips_md [0:NTHR-1]; // Interface mode per thread
  logic  [NTHR-1:0] t_eth_ref_clk;    // RMII reference clock per thread
  logic  [NTHR-1:0] t_eth_tx_en;      // RMII transmit enable per thread
  logic       [1:0] t_eth_txd [0:NTHR-1]; // RMII transmit data per thread

  logic  [NTHR-1:0] t_spi;            // Thread is in an SPI mode
  logic  [NTHR-1:0] t_i2c;            // Thread is in an I2C mode
  logic  [NTHR-1:0] t_i2s;            // Thread is in an I2S/PCM mode
  logic  [NTHR-1:0] t_uart;           // Thread is in UART mode
  logic  [NTHR-1:0] t_eth;            // Thread is in Ethernet mode
  logic  [NTHR-1:0] t_usb;            // Thread is in a USB mode
  logic  [NTHR-1:0] spi_own;          // Thread that drives the SPI pins
  logic  [NTHR-1:0] i2c_own;          // Thread that drives the I2C pins
  logic  [NTHR-1:0] i2s_own;          // Thread that drives the I2S/PCM pins
  logic  [NTHR-1:0] uart_own;         // Thread that drives the UART pins

/*******************************************************************************
  IPS AXI
*******************************************************************************/
  ips_axi ips_axi (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .ale              (ale),              // from top
        .prog             (prog),             // from top
        .reg_sram         (reg_sram),         // from top
        .rw               (rw),               // from top
        .ad               (gpio_in),          // from top

        .wr_ips_rdy       (wr_ips_rdy),       // from thread decode
        .rd_ips_rdy       (rd_ips_rdy),       // from thread decode
        .rd_ips_data      (rd_ips_data),      // from thread decode
        .wr_reg_rdy       (wr_reg_rdy),       // from thread decode
        .rd_reg_rdy       (rd_reg_rdy),       // from thread decode
        .rd_reg_data      (rd_reg_data),      // from thread decode

   // outputs
        .wr_ips_sel       (wr_ips_sel),       // to ips_thread
        .wr_en            (wr_en),            // to ips_thread
        .wr_data          (wr_data),          // to ips_thread
        .wr_be            (wr_be),            // to ips_thread
        .wr_addr          (wr_addr),          // to ips_thread
        .rd_ips_sel       (rd_ips_sel),       // to ips_thread
        .rd_en            (rd_en),            // to ips_thread
        .rd_addr          (rd_addr),          // to ips_thread
        .rd_reg_sel       (rd_reg_sel),       // to ips_thread
        .wr_reg_sel       (wr_reg_sel),       // to ips_thread
        .ad_oe            (ad_oe),            // to top
        .data_out         (data_out)          // to top
        );

/*******************************************************************************
  Thread decode. Registers only use address bits [4:0], so bits [7:5] pick
  the thread: word address 0x00-0x1F is thread 0, 0x20-0x3F thread 1,
  0x40-0x5F thread 2 and 0x60-0x7F thread 3 (Ethernet). 0x80-0xFF has no
  thread; reads there return 0. The SRAM uses all 8
  address bits, so SRAM writes go to every thread (each holds the same
  micro-code) and SRAM reads come from thread 0.
*******************************************************************************/
  assign wr_thr = wr_addr[7:5];
  assign rd_thr = rd_addr[7:5];

  always @ (*)
  begin
    for (int t = 0; t < NTHR; t = t + 1)
    begin
      t_wr_reg_sel[t] = wr_reg_sel & (wr_thr == t[2:0]);
      t_rd_reg_sel[t] = rd_reg_sel & (rd_thr == t[2:0]);
      t_rd_ips_sel[t] = rd_ips_sel & (t == 0);
    end
  end

  // Only the addressed thread answers, so the ready bits can be OR'ed
  assign wr_reg_rdy  = |t_wr_reg_rdy;
  assign rd_reg_rdy  = |t_rd_reg_rdy;
  assign rd_reg_data = (rd_thr < NTHR) ? t_rd_reg_data[rd_thr] : 32'h0;
  assign wr_ips_rdy  = t_wr_ips_rdy[0];
  assign rd_ips_rdy  = t_rd_ips_rdy[0];
  assign rd_ips_data = t_rd_ips_data[0];

/*******************************************************************************
  IPS Threads
*******************************************************************************/
  genvar i;
  generate
    for (i = 0; i < NTHR; i = i + 1)
    begin : g_thread
      ips_thread #(
        .ETH              (i == ETH_THR)      // Ethernet MAC in one thread
        ) ips_thread (
   // inputs
        .clk              (clk),              // from top
        .rst_n            (rst_n),            // from top

        .wr_ips_sel       (wr_ips_sel),       // from ips_axi, all threads
        .rd_ips_sel       (t_rd_ips_sel[i]),  // from thread decode
        .wr_reg_sel       (t_wr_reg_sel[i]),  // from thread decode
        .rd_reg_sel       (t_rd_reg_sel[i]),  // from thread decode
        .wr_en            (wr_en),            // from ips_axi
        .wr_be            (wr_be),            // from ips_axi
        .wr_addr          (wr_addr),          // from ips_axi
        .wr_data          (wr_data),          // from ips_axi
        .rd_en            (rd_en),            // from ips_axi
        .rd_addr          (rd_addr),          // from ips_axi

        .sdata_in         (t_sdata_in[i]),    // from pin routing
        .eth_crs_dv       (eth_crs_dv),       // from ips_iomux
        .eth_rxd          (eth_rx_d),         // from ips_iomux
        .eth_rx_er        (eth_rx_er),        // from ips_iomux

   // outputs
        .rd_ips_data      (t_rd_ips_data[i]), // to thread decode
        .rd_ips_rdy       (t_rd_ips_rdy[i]),  // to thread decode
        .wr_ips_rdy       (t_wr_ips_rdy[i]),  // to thread decode
        .rd_reg_data      (t_rd_reg_data[i]), // to thread decode
        .rd_reg_rdy       (t_rd_reg_rdy[i]),  // to thread decode
        .wr_reg_rdy       (t_wr_reg_rdy[i]),  // to thread decode

        .sdata_out        (t_sdata_out[i]),   // to pin routing
        .sdatao_oe_n      (t_sdatao_oe_n[i]), // to pin routing
        .sdatai_oe_n      (t_sdatai_oe_n[i]), // to pin routing
        .sclk_out         (t_sclk_out[i]),    // to pin routing
        .sclk_out_oe_n    (),                 // not used by ips_iomux
        .frame_out        (t_frame_out[i]),   // to pin routing
        .frame_oe_n       (t_frame_oe_n[i]),  // to pin routing (I2C SDA)
        .ips_md           (t_ips_md[i]),      // to mode decode
        .eth_ref_clk      (t_eth_ref_clk[i]), // to ips_iomux
        .eth_tx_en        (t_eth_tx_en[i]),   // to ips_iomux
        .eth_txd          (t_eth_txd[i]),     // to ips_iomux

        .tx_fifo_full     (),                 // no status register yet
        .tx_fifo_empty    (),                 // no status register yet
        .rx_fifo_full     (),                 // no status register yet
        .rx_fifo_empty    ()                  // no status register yet
        );
    end
  endgenerate

/*******************************************************************************
  Mode decode and pin routing. Each thread runs the one interface its ips_md
  selects, so up to four threads run SPI, I2C, I2S/PCM and UART in parallel.
  If two threads pick the same interface, the lower numbered thread drives
  the pins and the other one sees idle-high serial data. Ethernet is only
  connected when thread 3 (the MAC thread) selects it; its serial engine
  then drives MDC/MDIO, so PHY management is done in micro-code.
*******************************************************************************/
  always @ (*)
  begin
    for (int t = 0; t < NTHR; t = t + 1)
    begin
      t_spi[t]  = (t_ips_md[t] == `IPS_MD_SPI_MSTR) |
                  (t_ips_md[t] == `IPS_MD_SPI_SLV);
      t_i2c[t]  = (t_ips_md[t] == `IPS_MD_I2C_MSTR) |
                  (t_ips_md[t] == `IPS_MD_I2C_SLV);
      t_i2s[t]  = (t_ips_md[t] == `IPS_MD_I2S_MSTR) |
                  (t_ips_md[t] == `IPS_MD_I2S_SLV)  |
                  (t_ips_md[t] == `IPS_MD_PCM_MSTR) |
                  (t_ips_md[t] == `IPS_MD_PCM_SLV);
      t_uart[t] = (t_ips_md[t] == `IPS_MD_UART);
      t_eth[t]  = (t_ips_md[t] == `IPS_MD_ETHER);
      t_usb[t]  = (t_ips_md[t] == `IPS_MD_USB_HOST) |
                  (t_ips_md[t] == `IPS_MD_USB_TRGT);
    end
  end

  // Lowest numbered thread in each mode owns that interface
  assign spi_own  = t_spi  & ~(t_spi  - 1'b1);
  assign i2c_own  = t_i2c  & ~(t_i2c  - 1'b1);
  assign i2s_own  = t_i2s  & ~(t_i2s  - 1'b1);
  assign uart_own = t_uart & ~(t_uart - 1'b1);

  assign spi_en  = |t_spi;
  assign i2c_en  = |t_i2c;
  assign i2s_en  = |t_i2s;
  assign uart_en = |t_uart;
  assign eth_en  = t_eth[ETH_THR];
  assign usb_en  = |t_usb;

  // Engine signals of the owning thread; idle values when no thread owns it
  always @ (*)
  begin
    spi_slv          = 1'b0;
    spi_sdata_out    = 1'b1;
    spi_sdatao_oe_n  = 1'b1;
    spi_sdatai_oe_n  = 1'b1;
    spi_sclk         = 1'b0;
    i2c_slv          = 1'b0;
    i2c_sdata_out    = 1'b1;
    i2c_sdatao_oe_n  = 1'b1;
    i2c_sclk         = 1'b0;
    i2s_slv          = 1'b0;
    i2s_sdata_out    = 1'b1;
    i2s_sdatao_oe_n  = 1'b1;
    i2s_sclk         = 1'b0;
    i2s_frame        = 1'b0;
    uart_sdata_out   = 1'b1;
    uart_sdatao_oe_n = 1'b1;
    for (int t = 0; t < NTHR; t = t + 1)
    begin
      if (spi_own[t])
      begin
        spi_slv          = (t_ips_md[t] == `IPS_MD_SPI_SLV);
        spi_sdata_out    = t_sdata_out[t];
        spi_sdatao_oe_n  = t_sdatao_oe_n[t];
        spi_sdatai_oe_n  = t_sdatai_oe_n[t];
        spi_sclk         = t_sclk_out[t];
      end
      if (i2c_own[t])
      begin
        // The micro-code drives SDA directly through the frame bits
        // (SFRMOE = 0: SDA = SFRM) for START, repeated START and STOP;
        // otherwise SDA comes from the shift register
        i2c_slv          = (t_ips_md[t] == `IPS_MD_I2C_SLV);
        i2c_sdata_out    = ~t_frame_oe_n[t] ? t_frame_out[t] : t_sdata_out[t];
        i2c_sdatao_oe_n  = ~t_frame_oe_n[t] ? 1'b0 : t_sdatao_oe_n[t];
        i2c_sclk         = t_sclk_out[t];
      end
      if (i2s_own[t])
      begin
        i2s_slv          = (t_ips_md[t] == `IPS_MD_I2S_SLV) |
                           (t_ips_md[t] == `IPS_MD_PCM_SLV);
        i2s_sdata_out    = t_sdata_out[t];
        i2s_sdatao_oe_n  = t_sdatao_oe_n[t];
        i2s_sclk         = t_sclk_out[t];
        i2s_frame        = t_frame_out[t];
      end
      if (uart_own[t])
      begin
        uart_sdata_out   = t_sdata_out[t];
        uart_sdatao_oe_n = t_sdatao_oe_n[t];
      end
    end
  end

  // Received data goes back to the thread that owns the interface
  always @ (*)
  begin
    for (int t = 0; t < NTHR; t = t + 1)
      t_sdata_in[t] = (eth_en & (t == ETH_THR)) ? eth_mdio_in :
                      spi_own[t]  ? spi_sdata_in  :
                      i2c_own[t]  ? i2c_sdata_in  :
                      i2s_own[t]  ? i2s_sdata_in  :
                      uart_own[t] ? uart_sdata_in : 1'b1;
  end

/*******************************************************************************
  IPS IO Mux: A_D bus while prog = 1, protocol pins otherwise. Each interface
  has its own engine port set, driven by the thread that owns it.
*******************************************************************************/
  ips_iomux ips_iomux (
   // inputs
        .prog             (prog),             // from top
        .ad_oe            (ad_oe),            // from ips_axi
        .ad_data          (data_out),         // from ips_axi

        .spi_en           (spi_en),           // from mode decode
        .spi_slv          (spi_slv),          // from mode decode
        .spi_sdata_out    (spi_sdata_out),    // from SPI thread
        .spi_sdatao_oe_n  (spi_sdatao_oe_n),  // from SPI thread
        .spi_sdatai_oe_n  (spi_sdatai_oe_n),  // from SPI thread
        .spi_sclk         (spi_sclk),         // from SPI thread

        .i2c_en           (i2c_en),           // from mode decode
        .i2c_slv          (i2c_slv),          // from mode decode
        .i2c_sdata_out    (i2c_sdata_out),    // from I2C thread
        .i2c_sdatao_oe_n  (i2c_sdatao_oe_n),  // from I2C thread
        .i2c_sclk         (i2c_sclk),         // from I2C thread

        .i2s_en           (i2s_en),           // from mode decode
        .i2s_slv          (i2s_slv),          // from mode decode
        .i2s_sdata_out    (i2s_sdata_out),    // from I2S/PCM thread
        .i2s_sdatao_oe_n  (i2s_sdatao_oe_n),  // from I2S/PCM thread
        .i2s_sclk         (i2s_sclk),         // from I2S/PCM thread
        .i2s_frame        (i2s_frame),        // from I2S/PCM thread

        .uart_en          (uart_en),          // from mode decode
        .uart_sdata_out   (uart_sdata_out),   // from UART thread
        .uart_sdatao_oe_n (uart_sdatao_oe_n), // from UART thread

        .eth_en           (eth_en),           // from mode decode
        .eth_ref_clk      (t_eth_ref_clk[ETH_THR]), // from Ethernet thread
        .eth_mdc          (t_sclk_out[ETH_THR]),    // from Ethernet thread
        .eth_tx_en        (t_eth_tx_en[ETH_THR]),   // from Ethernet thread
        .eth_tx_d         (t_eth_txd[ETH_THR]),     // from Ethernet thread
        .eth_mdio_out     (t_sdata_out[ETH_THR]),   // from Ethernet thread
        .eth_mdio_oe      (~t_sdatao_oe_n[ETH_THR]),// from Ethernet thread

        .usb_en           (usb_en),           // from mode decode
        .ulpi_cs          (1'b0),             // no USB link yet
        .ulpi_data_out    (8'h00),            // no USB link yet
        .ulpi_data_oe     (1'b0),             // no USB link yet

        .gpi              (gpi),              // from top

   // outputs
        .spi_sdata_in     (spi_sdata_in),     // to SPI thread
        .i2c_sdata_in     (i2c_sdata_in),     // to I2C thread
        .i2s_sdata_in     (i2s_sdata_in),     // to I2S/PCM thread
        .uart_sdata_in    (uart_sdata_in),    // to UART thread
        .eth_crs_dv       (eth_crs_dv),       // to Ethernet thread
        .eth_rx_d         (eth_rx_d),         // to Ethernet thread
        .eth_rx_dv        (),                 // RMII uses CRS_DV only
        .eth_rx_er        (eth_rx_er),        // to Ethernet thread
        .eth_mdio_in      (eth_mdio_in),      // to Ethernet thread
        .ulpi_dir         (),                 // no USB link yet
        .ulpi_rst         (),                 // no USB link yet
        .ulpi_data_in     (),                 // no USB link yet
        .gpo              (gpo),              // to top
        .gpio_out         (gpio_out),         // to top
        .gpio_oe          (gpio_oe),          // to top

   // input
        .gpio_in          (gpio_in)           // from top
        );

 endmodule
