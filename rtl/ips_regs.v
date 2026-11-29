 `include "ips_defs.vh"
 module ips_regs (
   // inputs
        clk,                          // from top
        rst_n,                        // from top

        wr_reg_sel,                   // from ips_axi
        wr_en,                        // from ips_axi
        wr_data,                      // from ips_axi
        wr_addr,                      // from ips_axi
        wr_be,                        // from ips_axi
        rd_reg_sel,                   // from ips_axi
        rd_en,                        // from ips_axi
        rd_addr,                      // from ips_axi
        rxshft_data,                  // from ips_rxshft
        ips_bsy,                      // from ips_seq
        ips_irq,                      // from ips_seq

  // outputs
        clkgen_div,                   // to ips_clkgen
        tx_data,                      // to ips_txshft
        timer_val,                    // to ips_timer
        rout_addr,                    // to ips_seq
        ld_datat,                     // to ips_txshft
        start_pulse,                  // to ips_seq
        spi_slv_md,                   // to
        i2c_slv_md,                   // to
        lsbfirst,                     // to
        clk_pol,                      // to
        shft_pol,                     // to
        shft_size,                    // to
        i2c_addr_md,                  // to
        uart_md,                      // to
        uart_wl,                      // to
        uart_sbit,                    // to
        par_evn_odd,                  // to
        par_en,                       // to
        timer_mode,                   // to
        timer_rst,                    // to
        timer_en,                     // to
        wr_lock,                      // to ips_seq
        ld_clkgen,                    // to ips_clkgen
        clkgen_rst,                   // to ips_clkgen
        shft_rst,                     // to ips_txshft, ips_rxshft
        uart_taddr,                   // to
        usart_taddr,                  // to
        ouart_taddr,                  // to
        uart_raddr,                   // to
        usart_raddr,                  // to
        ouart_raddr,                  // to
        spi_taddr,                    // to
        i2c_taddr,                    // to
        i2s_taddr,                    // to
        owi_taddr,                    // to
        prop_taddr,                   // to
        spi_raddr,                    // to
        i2c_raddr,                    // to
        i2s_raddr,                    // to
        owi_raddr,                    // to
        prop_raddr,                   // to
        rx_load,                      // to
        ips_md,                       // to ips_io_muxing

        rd_reg_data,                  // to ips_axi
        wr_reg_rdy,                   // to ips_axi
        rd_reg_rdy                    // to ips_axi
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // from top
  input         rst_n;                // from top

  input         wr_reg_sel;           // Block select for writing registers
  input         rd_reg_sel;           // Block select for reading registers
  input   [3:0] wr_be;                // Write Byte enable
  input   [5:0] wr_addr;              // Address for writing registers
  input   [5:0] rd_addr;              // Address for reading registers
  input         wr_en;                // Write enable for writing registers
  input         rd_en;                // Read enable for reading registers
  input  [31:0] wr_data;              // Write data for writing registers
  input  [31:0] rxshft_data;          // Receive shift register data
  input         ips_bsy;              // Sequencer busy
  input         ips_irq;              // Sequencer interrupt request bit

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] clkgen_div;           // Clock generator divider value
  output [31:0] tx_data;              // Data transmit value
  output [31:0] timer_val;            // Timer value
  output  [7:0] rout_addr;            // Micro-Code routine address to be executed
  output        ld_datat;             // Write enable for transmit data reg.
  output        start_pulse;          // Start pulse for transaction
  output        spi_slv_md;           // SPI slave mode
  output        i2c_slv_md;           // I2C slave mode
  output        lsbfirst;             // Shift LSB data first
  output        clk_pol;              // Serial clock polarity
  output        shft_pol;             // Serial data shift on which clk polarity
  output  [1:0] shft_size;            // Serial data shift size (8,16,24,32)
  output        i2c_addr_md;          // I2C address mode (7bit, 10bit)
  output        uart_md;              // UART mode
  output  [1:0] uart_wl;              // UART word length (5,6,7,8 bits)
  output        uart_sbit;            // UART stop bits (1,1.5,2)
  output        par_evn_odd;          // Parity even or odd
  output        par_en;               // Parity enable
  output        timer_mode;           // Timer mode (serial clock or PWM)
  output        timer_rst;            // Timer reset
  output        timer_en;             // Timer enable
  output        wr_lock;              // Write/Read lock from local side
  output        ld_clkgen;            // Load clock generator divider
  output        clkgen_rst;           // Clock generation reset
  output        shft_rst;             // Shift register reset
  output        rx_load;              // Load receive shift register

  output  [7:0] uart_taddr;           // UART code transmit start addr
  output  [7:0] usart_taddr;          // Synch. UART code transmit start addr
  output  [7:0] ouart_taddr;          // Oversample UART code transmit start addr
  output  [7:0] uart_raddr;           // UART code receive start addr
  output  [7:0] usart_raddr;          // Synch. UART code receive start addr
  output  [7:0] ouart_raddr;          // Oversample UART code receive start addr
  output  [7:0] spi_taddr;            // SPI code transmit start addr
  output  [7:0] i2c_taddr;            // I2C UART code transmit start addr
  output  [7:0] i2s_taddr;            // I2S UART code transmit start addr
  output  [7:0] owi_taddr;            // OWI UART code transmit start addr
  output  [7:0] prop_taddr;           // Proprietary UART code transmit start addr
  output  [7:0] spi_raddr;            // SPI code receive start addr
  output  [7:0] i2c_raddr;            // I2C UART code receive start addr
  output  [7:0] i2s_raddr;            // I2S UART code receive start addr
  output  [7:0] owi_raddr;            // OWI UART code receive start addr
  output  [7:0] prop_raddr;           // Proprietary UART code receive start addr

  output [31:0] rd_reg_data;          // read data to ips_axi
  output        wr_reg_rdy;           // data ready to ips_axi
  output        rd_reg_rdy;           // data ready to ips_axi
  output  [4:0] ips_md;               // Interface mode in which ips is func.

/*******************************************************************************
  wires and regs
*******************************************************************************/
  logic         rd_cfg;               // Read enable for configuration reg.
  logic         rd_clkgen_val;        // Read enable for clock divider reg.
  logic         rd_utra;              // Read enable for UART xmt routine addr
  logic         rd_urra;              // Read enable for UART recv. routine addr
  logic         rd_stra1;             // Read enable for serial xmt routine addr1
  logic         rd_stra2;             // Read enable for serial xmt routine addr2
  logic         rd_srra1;             // Read enable for serial recv. routine addr1
  logic         rd_srra2;             // Read enable for serial recv. routine addr2
  logic         rd_datat;             // Read enable for transmit data reg.
  logic         rd_datar;             // Read enable for receive data reg.
  logic         rd_timreg;            // Read enable for timing reg.
  logic         rd_err;               // Read enable for error reg.
  logic         rd_ien;               // Read enable for interrupt enable reg.
  logic         rd_isen;              // Read enable for interrupt status reg.
  logic         rd_ipse;              // Read enable for IPS enable reg.
  logic         we_cfg;               // Write enable for configuration reg.
  logic         we_clkgen_val;        // Write enable for clock divider reg.
  logic         we_utra;              // Write enable for UART xmt routine addr
  logic         we_urra;              // Write enable for UART recv. routine addr
  logic         we_stra1;             // Write enable for serial xmt routine addr1
  logic         we_stra2;             // Write enable for serial xmt routine addr2
  logic         we_srra1;             // Write enable for serial recv. routine addr1
  logic         we_srra2;             // Write enable for serial recv. routine addr2
  logic         we_datat;             // Write enable for transmit data reg.
  logic         we_datar;             // Write enable for receive data reg.
  logic         we_timreg;            // Write enable for timing reg.
  logic         we_err;               // Write enable for error reg.
  logic         we_ien;               // Write enable for interrupt enable reg.
  logic         we_isen;              // Write enable for interrupt status reg.
  logic         we_ipse;              // Write enable for IPS enable reg.
  logic  [31:0] rd_reg_data;          // Register read data
  logic         spi_slv_md;           // SPI slave mode
  logic         i2c_slv_md;           // I2C slave mode
  logic         lsbfirst;             // Shift LSB data first
  logic         clk_pol;              // Serial clock polarity
  logic         shft_pol;             // Serial data shift on which clk polarity
  logic   [1:0] shft_size;            // Serial data shift size (8,16,24,32)
  logic         i2c_addr_md;          // I2C address mode (7bit, 10bit)
  logic         uart_md;              // UART mode
  logic   [1:0] uart_wl;              // UART word length (5,6,7,8 bits)
  logic         uart_sbit;            // UART stop bits (1,1.5,2)
  logic         par_evn_odd;          // Parity even or odd
  logic         par_en;               // Parity enable
  logic         timer_mode;           // Timer mode (serial clock or PWM)
  logic         timer_rst;            // Timer reset
  logic         timer_en;             // Timer enable
  logic         wr_lock;              // Write/Read lock from local side
  logic         clkgen_rst;           // Clock generation reset
  logic         shft_rst;             // Shift register reset

  logic   [7:0] uart_taddr;           // UART code transmit start addr
  logic   [7:0] usart_taddr;          // Synch. UART code transmit start addr
  logic   [7:0] ouart_taddr;          // Oversample UART code transmit start addr
  logic   [7:0] uart_raddr;           // UART code receive start addr
  logic   [7:0] usart_raddr;          // Synch. UART code receive start addr
  logic   [7:0] ouart_raddr;          // Oversample UART code receive start addr
  logic   [7:0] spi_taddr;            // SPI code transmit start addr
  logic   [7:0] i2c_taddr;            // I2C UART code transmit start addr
  logic   [7:0] i2s_taddr;            // I2S UART code transmit start addr
  logic   [7:0] owi_taddr;            // OWI UART code transmit start addr
  logic   [7:0] prop_taddr;           // Proprietary UART code transmit start addr
  logic   [7:0] spi_raddr;            // SPI code receive start addr
  logic   [7:0] i2c_raddr;            // I2C UART code receive start addr
  logic   [7:0] i2s_raddr;            // I2S UART code receive start addr
  logic   [7:0] owi_raddr;            // OWI UART code receive start addr
  logic   [7:0] prop_raddr;           // Proprietary UART code receive start addr
  logic   [7:0] rout_addr;            // Micro-Code routine address to be executed
  logic         rd_reg_rdy;           // Read Register data completion
  logic         wr_reg_rdy;           // Write Register data completion
  logic  [31:0] cfg;                  // Configuration register
  logic  [31:0] clkgen_div;           // Clock generator divider value
  logic  [31:0] tx_data;              // Data transmit value
  logic  [31:0] timer_val;            // Timer value
  logic  [15:0] rout_addr_r;          // Micro-Code routine address to be executed
  logic  [31:0] tuart_addr;           // UART code transmit start addr
  logic  [31:0] ruart_addr;           // UART code receive start addr
  logic  [31:0] stra1_addr;           // Serial interface code transmit start addr1
  logic  [31:0] stra2_addr;           // Serial interface code transmit start addr2
  logic  [31:0] srra1_addr;           // Serial interface code receive start addr1
  logic  [31:0] srra2_addr;           // Serial interface code receive start addr2
  logic  [31:0] rd_rem_data;          // Read remember data
  logic         start_pulse;          // Start pulse for transaction
  logic         ld_datat;             // Load transmit shift register
  logic         ld_clkgen;            // Load clock generator divider
  logic         rx_load;              // Load receive shift register
  logic   [4:0] ips_md;               // Interface mode in which ips is func.

/*******************************************************************************
  Read enable decode of registers
*******************************************************************************/
  assign rd_cfg         = rd_reg_sel & (rd_addr == `CFG);
  assign rd_clkgen_val  = rd_reg_sel & (rd_addr == `CLKGEN_VAL);
  assign rd_utra        = rd_reg_sel & (rd_addr == `UTRA);
  assign rd_urra        = rd_reg_sel & (rd_addr == `URRA);
  assign rd_stra1       = rd_reg_sel & (rd_addr == `STRA1);
  assign rd_stra2       = rd_reg_sel & (rd_addr == `STRA2);
  assign rd_srra1       = rd_reg_sel & (rd_addr == `SRRA1);
  assign rd_srra2       = rd_reg_sel & (rd_addr == `SRRA2);
  assign rd_datat       = rd_reg_sel & (rd_addr == `DATAT);
  assign rd_datar       = rd_reg_sel & (rd_addr == `DATAR);
  assign rd_timreg      = rd_reg_sel & (rd_addr == `TIMREG);
  assign rd_err         = rd_reg_sel & (rd_addr == `ERR);
  assign rd_ien         = rd_reg_sel & (rd_addr == `IEN);
  assign rd_isen        = rd_reg_sel & (rd_addr == `ISEN);
  assign rd_ipse        = rd_reg_sel & (rd_addr == `IPSE);

/*******************************************************************************
  Write enable decode of registers
*******************************************************************************/
  assign we_cfg         = wr_reg_sel & (wr_addr == `CFG);
  assign we_clkgen_val  = wr_reg_sel & (wr_addr == `CLKGEN_VAL);
  assign we_utra        = wr_reg_sel & (wr_addr == `UTRA);
  assign we_urra        = wr_reg_sel & (wr_addr == `URRA);
  assign we_stra1       = wr_reg_sel & (wr_addr == `STRA1);
  assign we_stra2       = wr_reg_sel & (wr_addr == `STRA2);
  assign we_srra1       = wr_reg_sel & (wr_addr == `SRRA1);
  assign we_srra2       = wr_reg_sel & (wr_addr == `SRRA2);
  assign we_datat       = wr_reg_sel & (wr_addr == `DATAT);
  assign we_datar       = wr_reg_sel & (wr_addr == `DATAR);
  assign we_timreg      = wr_reg_sel & (wr_addr == `TIMREG);
  assign we_err         = wr_reg_sel & (wr_addr == `ERR);
  assign we_ien         = wr_reg_sel & (wr_addr == `IEN);
  assign we_isen        = wr_reg_sel & (wr_addr == `ISEN);
  assign we_ipse        = wr_reg_sel & (wr_addr == `IPSE);

/*******************************************************************************
  Configuration register
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      cfg <= 32'h0000_0000;
    else if (wr_en & we_cfg)
    begin
      cfg[7:0]   <= wr_be[0] ? wr_data[7:0] : cfg[7:0];
      cfg[15:8]  <= wr_be[1] ? {1'b0,wr_data[14:8]} : cfg[15:8];
      cfg[23:16] <= wr_be[2] ? wr_data[23:16]: cfg[23:16] ;
      cfg[31:24] <= wr_be[3] ? {wr_data[31:30],6'h00} : cfg[31:24];
    end
    else
      cfg  <= {2'b00,cfg[29:0]};
  end

// New to accomodate mode pins for pin muxing
  assign spi_slv_md      = cfg[0];
  assign i2c_slv_md      = cfg[1];
  assign i2c_addr_md     = cfg[2];
  assign wr_lock         = cfg[3];
  assign lsbfirst        = cfg[4];
  assign shft_pol        = cfg[5];
  assign shft_size       = cfg[7:6];
  assign clk_pol         = cfg[8];
  assign uart_md         = cfg[9];
  assign uart_wl         = cfg[11:10];
  assign uart_sbit       = cfg[12];
  assign par_evn_odd     = cfg[13];
  assign par_en          = cfg[14];
  assign timer_mode      = cfg[16];
  assign timer_rst       = cfg[17];
  assign timer_en        = cfg[18];
  assign ips_md          = cfg[23:19];
  assign clkgen_rst      = cfg[30];
  assign shft_rst        = cfg[31];
/*old commented out
  assign spi_slv_md      = cfg[0];
  assign i2c_slv_md      = cfg[1];
  assign i2c_addr_md     = cfg[2];
  assign wr_lock         = cfg[3];
  assign lsbfirst        = cfg[4];
  assign shft_pol        = cfg[5];
  assign shft_size       = cfg[7:6];
  assign clk_pol         = cfg[8];
  assign uart_md         = cfg[9];
  assign uart_wl         = cfg[11:10];
  assign uart_sbit       = cfg[12];
  assign par_evn_odd     = cfg[13];
  assign par_en          = cfg[14];
  assign timer_mode      = cfg[16];
  assign timer_rst       = cfg[17];
  assign timer_en        = cfg[18];
  assign clkgen_rst      = cfg[30];
  assign shft_rst        = cfg[31];
*/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rx_load <= 1'b0;
    else if (wr_en & we_cfg)
      rx_load <= 1'b1;
    else
      rx_load <= 1'b0;
  end

/*******************************************************************************
  UART transmit routine address
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      tuart_addr <= {1'b0,`OUART_TXADDR,2'h0,1'b0,`SUART_TXADDR,3'h0,1'b0,`UART_TXADDR};
    else if (wr_en & we_utra)
    begin
      tuart_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : tuart_addr[7:0] ;
      tuart_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : tuart_addr[15:8];
      tuart_addr[23:16] <= wr_be[2] ? {wr_data[23],3'h0,wr_data[19:16]}
                                    : tuart_addr[23:16];
      tuart_addr[31:24] <= wr_be[3] ? {1'b0,wr_data[30:24]} : tuart_addr[31:24];
    end
  end

  assign uart_taddr  = tuart_addr[7:0];
  assign usart_taddr = tuart_addr[19:12];
  assign ouart_taddr = tuart_addr[30:23];

/*******************************************************************************
  UART receive routine address
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ruart_addr <= {1'b0,`OUART_RXADDR,2'h0,1'b0,`SUART_RXADDR,3'h0,1'b0,`UART_RXADDR};
    else if (wr_en & we_urra)
    begin
      ruart_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : ruart_addr[7:0];
      ruart_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : ruart_addr[15:8];
      ruart_addr[23:16] <= wr_be[2] ? {wr_data[23],3'h0,wr_data[19:16]}
                                    : ruart_addr[23:16];
      ruart_addr[31:24] <= wr_be[3] ? {1'b0,wr_data[30:24]} : ruart_addr[31:24];
    end
  end

  assign uart_raddr  = ruart_addr[7:0];
  assign usart_raddr = ruart_addr[19:12];
  assign ouart_raddr = ruart_addr[30:23];

/*******************************************************************************
  Serial transmit routine address 1
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      stra1_addr <= {1'b0,`I2S_TXADDR,2'h0,1'b0,`I2C_TXADDR,3'h0,1'b0,`SPI_TXADDR};
    else if (wr_en & we_stra1)
    begin
      stra1_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : stra1_addr[7:0];
      stra1_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : stra1_addr[15:8];
      stra1_addr[23:16] <= wr_be[2] ? {wr_data[23],3'h0,wr_data[19:16]}
                                    : stra1_addr[23:16];
      stra1_addr[31:24] <= wr_be[3] ? {1'b0,wr_data[30:24]}
                                    : stra1_addr[31:24];
    end
  end

  assign spi_taddr = stra1_addr[7:0];
  assign i2c_taddr = stra1_addr[19:12];
  assign i2s_taddr = stra1_addr[30:23];

/*******************************************************************************
  Serial transmit routine address 2
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      stra2_addr <= {11'h000,1'b0,`PROP_TXADDR,3'h0,1'b0,`OWI_TXADDR};
    else if (wr_en & we_stra2)
    begin
      stra2_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : stra2_addr[7:0];
      stra2_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : stra2_addr[15:8];
      stra2_addr[23:16] <= wr_be[2] ? {4'h0, wr_data[19:16]}
                                    : stra2_addr[23:16];
    end
  end

  assign owi_taddr = stra2_addr[7:0];
  assign prop_taddr = stra2_addr[19:12];

/*******************************************************************************
  Serial receive routine address 1
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      srra1_addr <= {1'b0,`I2S_RXADDR,2'h0,1'b0,`I2C_RXADDR,3'h0,1'b0,`SPI_RXADDR};
    else if (wr_en & we_srra1)
    begin
      srra1_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : srra1_addr[7:0];
      srra1_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : srra1_addr[15:8];
      srra1_addr[23:16] <= wr_be[2] ? {wr_data[23],3'h0,wr_data[19:16]}
                                    : srra1_addr[23:16];
      srra1_addr[31:24] <= wr_be[3] ? {1'b0,wr_data[30:24]} : srra1_addr[31:24];
    end
  end

  assign spi_raddr = srra1_addr[7:0];
  assign i2c_raddr = srra1_addr[19:12];
  assign i2s_raddr = srra1_addr[30:23];

/*******************************************************************************
  Serial receive routine address 2
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      srra2_addr <= {11'h000,1'b0,`PROP_RXADDR,3'h0,1'b0,`OWI_RXADDR};
    else if (wr_en & we_srra2)
    begin
      srra2_addr[7:0]   <= wr_be[0] ? wr_data[7:0] : srra2_addr[7:0];
      srra2_addr[15:8]  <= wr_be[1] ? {wr_data[15:12],4'h0}
                                    : srra2_addr[15:8];
      srra2_addr[23:16] <= wr_be[2] ? {4'h0, wr_data[19:16]}
                                    : srra2_addr[23:16];
    end
  end

  assign owi_raddr = srra2_addr[7:0];
  assign prop_raddr = srra2_addr[19:12];

/*******************************************************************************
  Clock generator value register
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      clkgen_div <= 32'h0000_0000;
    else if (wr_en & we_clkgen_val)
    begin
      clkgen_div[7:0]   <= wr_be[0] ? wr_data[7:0]   : clkgen_div[7:0];
      clkgen_div[15:8]  <= wr_be[1] ? wr_data[15:8]  : clkgen_div[15:8];
      clkgen_div[23:16] <= wr_be[2] ? wr_data[23:16] : clkgen_div[23:16];
      clkgen_div[31:24] <= wr_be[3] ? wr_data[31:24] : clkgen_div[31:24];
    end
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ld_clkgen <= 1'b0;
    else if (wr_en & we_clkgen_val)
      ld_clkgen <= 1'b1;
    else
      ld_clkgen <= 1'b0;
  end
/*******************************************************************************
  Data transmit register
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      tx_data <= 32'h0000_0000;
    else if (wr_en & we_datat)
    begin
      tx_data[7:0]   <= wr_be[0] ? wr_data[7:0]   : tx_data[7:0];
      tx_data[15:8]  <= wr_be[1] ? wr_data[15:8]  : tx_data[15:8];
      tx_data[23:16] <= wr_be[2] ? wr_data[23:16] : tx_data[23:16];
      tx_data[31:24] <= wr_be[3] ? wr_data[31:24] : tx_data[31:24];
    end
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      ld_datat <= 1'b0;
    else if (wr_en & we_datat)
      ld_datat <= 1'b1;
    else
      ld_datat <= 1'b0;
  end

/*******************************************************************************
  Timing register value register
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      timer_val <= 32'h0000_0000;
    else if (wr_en & we_timreg)
    begin
      timer_val[7:0]   <= wr_be[0] ? wr_data[7:0]   : timer_val[7:0];
      timer_val[15:8]  <= wr_be[1] ? wr_data[15:8]  : timer_val[15:8];
      timer_val[23:16] <= wr_be[2] ? wr_data[23:16] : timer_val[23:16];
      timer_val[31:24] <= wr_be[3] ? wr_data[31:24] : timer_val[31:24];
    end
  end

/*******************************************************************************
  IPS enable register
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rout_addr_r <= 16'h0000;
    else if (wr_en & we_ipse)
    begin
      rout_addr_r[7:0] <= wr_be[0] ? wr_data[7:0] : rout_addr_r[7:0];
      rout_addr_r[15:8] <= wr_be[1] ? 8'h00 : rout_addr_r[15:8];
    end
  end

  assign rout_addr = rout_addr_r[7:0];

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      start_pulse <= 1'b0;
    else if (wr_en & we_ipse)
      start_pulse <= 1'b1;
    else
      start_pulse <= 1'b0;
  end

/*******************************************************************************
  Register read mux
*******************************************************************************/
  /*
  always @ (*)
  begin
    casez ({rd_en,rd_datar,rd_ipse,rd_timreg,rd_datat,
           rd_srra2,rd_srra1,rd_stra2,rd_stra1,rd_urra,rd_utra,rd_clkgen_val,
           rd_cfg})
    {13'b1???????????1}: rd_reg_data = cfg;
    {13'b1??????????1?}: rd_reg_data = clkgen_div;
    {13'b1?????????1??}: rd_reg_data = tuart_addr;
    {13'b1????????1???}: rd_reg_data = ruart_addr;
    {13'b1???????1????}: rd_reg_data = stra1_addr;
    {13'b1??????1?????}: rd_reg_data = stra2_addr;
    {13'b1?????1??????}: rd_reg_data = srra1_addr;
    {13'b1????1???????}: rd_reg_data = srra2_addr;
    {13'b1???1????????}: rd_reg_data = tx_data;
    {13'b1??1?????????}: rd_reg_data = timer_val;
    {13'b1?1??????????}: rd_reg_data = {16'h0000,rout_addr_r};
    {13'b11???????????}: rd_reg_data = rxshft_data;
    default: rd_reg_data = rd_rem_data;
    endcase
  end
*/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_reg_data <= 'h0;
    else begin
    casez ({rd_en,rd_datar,rd_ipse,rd_timreg,rd_datat,
           rd_srra2,rd_srra1,rd_stra2,rd_stra1,rd_urra,rd_utra,rd_clkgen_val,
           rd_cfg})
    {13'b1???????????1}: rd_reg_data <= cfg;
    {13'b1??????????1?}: rd_reg_data <= clkgen_div;
    {13'b1?????????1??}: rd_reg_data <= tuart_addr;
    {13'b1????????1???}: rd_reg_data <= ruart_addr;
    {13'b1???????1????}: rd_reg_data <= stra1_addr;
    {13'b1??????1?????}: rd_reg_data <= stra2_addr;
    {13'b1?????1??????}: rd_reg_data <= srra1_addr;
    {13'b1????1???????}: rd_reg_data <= srra2_addr;
    {13'b1???1????????}: rd_reg_data <= tx_data;
    {13'b1??1?????????}: rd_reg_data <= timer_val;
    {13'b1?1??????????}: rd_reg_data <= {16'h0000,rout_addr_r};
    {13'b11???????????}: rd_reg_data <= rxshft_data;
    //default: rd_reg_data = rd_rem_data;
    endcase
    end
  end
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_rem_data <= 32'h0000_0000;
    else
      rd_rem_data   <= rd_reg_data;
  end

/*******************************************************************************
  Ready generation logic
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rd_reg_rdy <= 1'b0;
    else
      rd_reg_rdy   <= (rd_en & rd_reg_sel);
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      wr_reg_rdy <= 1'b0;
    else
      wr_reg_rdy   <= (wr_en & wr_reg_sel);
  end

 endmodule
