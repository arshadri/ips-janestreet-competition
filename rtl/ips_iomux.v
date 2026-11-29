 `include "ips_defs.vh"
 module ips_iomux (
   // inputs
        prog,                         // from top
        ad_oe,                        // from ips_axi
        ad_data,                      // from ips_axi

        spi_en,                       // from mode decode
        spi_slv,                      // from mode decode
        spi_sdata_out,                // from SPI engine
        spi_sdatao_oe_n,              // from SPI engine
        spi_sdatai_oe_n,              // from SPI engine
        spi_sclk,                     // from SPI engine

        i2c_en,                       // from mode decode
        i2c_slv,                      // from mode decode
        i2c_sdata_out,                // from I2C engine
        i2c_sdatao_oe_n,              // from I2C engine
        i2c_sclk,                     // from I2C engine

        i2s_en,                       // from mode decode
        i2s_slv,                      // from mode decode
        i2s_sdata_out,                // from I2S/PCM engine
        i2s_sdatao_oe_n,              // from I2S/PCM engine
        i2s_sclk,                     // from I2S/PCM engine
        i2s_frame,                    // from I2S/PCM engine

        uart_en,                      // from mode decode
        uart_sdata_out,               // from UART engine
        uart_sdatao_oe_n,             // from UART engine

        eth_en,                       // from mode decode
        eth_ref_clk,                  // from Ethernet MAC
        eth_mdc,                      // from Ethernet MAC
        eth_tx_en,                    // from Ethernet MAC
        eth_tx_d,                     // from Ethernet MAC
        eth_mdio_out,                 // from Ethernet MAC
        eth_mdio_oe,                  // from Ethernet MAC

        usb_en,                       // from mode decode
        ulpi_cs,                      // from USB link
        ulpi_data_out,                // from USB link
        ulpi_data_oe,                 // from USB link

        gpi,                          // from top

   // outputs
        spi_sdata_in,                 // to SPI engine
        i2c_sdata_in,                 // to I2C engine
        i2s_sdata_in,                 // to I2S/PCM engine
        uart_sdata_in,                // to UART engine
        eth_crs_dv,                   // to Ethernet MAC
        eth_rx_d,                     // to Ethernet MAC
        eth_rx_dv,                    // to Ethernet MAC
        eth_rx_er,                    // to Ethernet MAC
        eth_mdio_in,                  // to Ethernet MAC
        ulpi_dir,                     // to USB link
        ulpi_rst,                     // to USB link
        ulpi_data_in,                 // to USB link
        gpo,                          // to top
        gpio_out,                     // to top, gpio pad drive value
        gpio_oe,                      // to top, gpio pad output enable

   // input from the gpio pads
        gpio_in                       // from top
        );

/*******************************************************************************
  Pin map when prog = 0. SPI, I2C, I2S/PCM and UART use separate pins and can
  be enabled in any combination, each from its own engine. Ethernet and USB
  overlap the other interfaces and are exclusive: while usb_en or eth_en is
  set (USB first) only that interface is connected.

           pin  SPI      I2C      I2S/PCM    UART       USB        Ethernet
  gpi[0]    5   -        -        -          UART_RX    ULPI_DIR   CRS_DV
  gpi[1]    6   -        -        -          -          ULPI_RST   RX_D0
  gpi[2]    7   -        -        -          -          -          RX_D1
  gpi[3]    8   -        -        -          -          -          (RX_DV)
  gpo[0]    9   SPI_CS   -        -          -          CS         -
  gpo[1]   10   SPI_CLK  -        -          -          -          MDC
  gpo[2]   11   -        -        Frame      -          -          TX_EN
  gpo[3]   12   -        I2C_CLK  -          -          -          TX_D0
  gpo[4]   13   -        -        MCLK       -          -          TX_D1
  gpo[5]   14   -        -        BCLK       -          -          REF_CLK
  gpo[6]   15   -        -        -          UART_TX    -          -
  gpo[7]   16   -        -        -          -          -          -
  gpio[0]  17   SPI_D    -        -          -          ULPI_D0    MDIO
  gpio[1]  18   -        I2C_D    -          -          ULPI_D1    RX_ER
  gpio[2]  19   -        -        SDI/PCMI   -          ULPI_D2    -
  gpio[3]  20   -        -        SDO/PCMO   -          ULPI_D3    -
  gpio[7:4]     -        -        -          -          ULPI_D7:4  -

  Ethernet is RMII. REF_CLK is the 50 MHz reference the MAC drives to the
  PHY; RX_DV is not used (RMII has CRS_DV only). MDC and MDIO come from the
  Ethernet thread's serial engine.

  In slave modes the clock, chip select and frame come from the external
  master, but they sit on output-only pins, so they are neither driven nor
  received; only the data pins are muxed. MCLK has no source yet and is held
  low. The UART transmit line idles high (mark) whenever its engine is not
  driving, including while UART is disabled, so a UART receiver on the pin
  never sees a false start bit.

  While prog = 1, gpio is the A_D programming bus: the core drives it with
  ad_data only during read data beats (ad_oe), and every input taken from
  gpio is held idle.

  gpio has no tri-states inside the core: each pin has a drive value
  (gpio_out), an output enable (gpio_oe) and an input (gpio_in). The pad
  (I/O cell, the Tiny Tapeout uio pins, or an FPGA IOBUF in a board top)
  drives the pin with gpio_out while gpio_oe is 1 and returns the pin level
  on gpio_in.
*******************************************************************************/

/*******************************************************************************
  inputs
*******************************************************************************/
  input         prog;                 // Register/SRAM programming cycle
  input         ad_oe;                // A_D bus read data output enable
  input   [7:0] ad_data;              // A_D bus read data

  input         spi_en;               // SPI enable
  input         spi_slv;              // SPI slave mode
  input         spi_sdata_out;        // SPI data out
  input         spi_sdatao_oe_n;      // SPI data out enable
  input         spi_sdatai_oe_n;      // SPI data in enable
  input         spi_sclk;             // SPI clock

  input         i2c_en;               // I2C enable
  input         i2c_slv;              // I2C slave mode
  input         i2c_sdata_out;        // I2C data out
  input         i2c_sdatao_oe_n;      // I2C data out enable
  input         i2c_sclk;             // I2C clock

  input         i2s_en;               // I2S/PCM enable
  input         i2s_slv;              // I2S/PCM slave mode
  input         i2s_sdata_out;        // I2S/PCM data out
  input         i2s_sdatao_oe_n;      // I2S/PCM data out enable
  input         i2s_sclk;             // I2S/PCM bit clock
  input         i2s_frame;            // I2S/PCM frame

  input         uart_en;              // UART enable
  input         uart_sdata_out;       // UART data out
  input         uart_sdatao_oe_n;     // UART data out enable

  input         eth_en;               // Ethernet enable
  input         eth_ref_clk;          // Ethernet RMII 50 MHz reference clock
  input         eth_mdc;              // Ethernet management clock
  input         eth_tx_en;            // Ethernet transmit enable
  input   [1:0] eth_tx_d;             // Ethernet transmit data
  input         eth_mdio_out;         // Ethernet management data out
  input         eth_mdio_oe;          // Ethernet management data out enable

  input         usb_en;               // USB enable
  input         ulpi_cs;              // ULPI chip select
  input   [7:0] ulpi_data_out;        // ULPI data out
  input         ulpi_data_oe;         // ULPI data out enable

  input   [3:0] gpi;                  // General inputs

/*******************************************************************************
  outputs
*******************************************************************************/
  output        spi_sdata_in;         // SPI data in
  output        i2c_sdata_in;         // I2C data in
  output        i2s_sdata_in;         // I2S/PCM data in
  output        uart_sdata_in;        // UART data in
  output        eth_crs_dv;           // Ethernet carrier sense / data valid
  output  [1:0] eth_rx_d;             // Ethernet receive data
  output        eth_rx_dv;            // Ethernet receive data valid
  output        eth_rx_er;            // Ethernet receive error
  output        eth_mdio_in;          // Ethernet management data in
  output        ulpi_dir;             // ULPI direction
  output        ulpi_rst;             // ULPI reset
  output  [7:0] ulpi_data_in;         // ULPI data in
  output  [7:0] gpo;                  // General outputs
  output  [7:0] gpio_out;             // gpio drive value
  output  [7:0] gpio_oe;              // gpio output enable (1 = drive)

/*******************************************************************************
  gpio pad input
*******************************************************************************/
  input   [7:0] gpio_in;              // gpio pin level, A_D bus

/*******************************************************************************
  wires
*******************************************************************************/
  logic   [7:0] gpo;                  // General outputs
  logic   [7:0] gpio_out;             // gpio drive value
  logic   [7:0] gpio_oe;              // gpio output enable
  logic   [7:0] pin_out;              // Protocol drive value for gpio
  logic   [7:0] pin_oe;               // Protocol output enable for gpio
  logic         usb_on;               // USB owns the pins
  logic         eth_on;               // Ethernet owns the pins
  logic         par_on;               // Parallel interfaces own the pins
  logic         spi_on;               // SPI connected
  logic         i2c_on;               // I2C connected
  logic         i2s_on;               // I2S/PCM connected
  logic         uart_on;              // UART connected
  logic         spi_cs_n;             // SPI chip select

/*******************************************************************************
  Pin ownership
*******************************************************************************/
  assign usb_on  = usb_en;
  assign eth_on  = eth_en & ~usb_en;
  assign par_on  = ~usb_en & ~eth_en;
  assign spi_on  = par_on & spi_en;
  assign i2c_on  = par_on & i2c_en;
  assign i2s_on  = par_on & i2s_en;
  assign uart_on = par_on & uart_en;

  // Chip select is active while the engine enables either data direction
  assign spi_cs_n = spi_sdatao_oe_n & spi_sdatai_oe_n;

/*******************************************************************************
  Output pins
*******************************************************************************/
  always @ (*)
  begin
    gpo    = 8'h00;
    gpo[6] = 1'b1;                    // UART_TX idles high when UART is off
    if (usb_on)
      gpo[0] = ulpi_cs;
    else if (eth_on)
    begin
      gpo[1] = eth_mdc;
      gpo[5] = eth_ref_clk;
      gpo[2] = eth_tx_en;
      gpo[3] = eth_tx_d[0];
      gpo[4] = eth_tx_d[1];
    end
    else
    begin
      if (spi_on & ~spi_slv)
      begin
        gpo[0] = spi_cs_n;
        gpo[1] = spi_sclk;
      end
      if (i2c_on & ~i2c_slv)
        gpo[3] = i2c_sclk;
      if (i2s_on & ~i2s_slv)
      begin
        gpo[2] = i2s_frame;
        gpo[4] = 1'b0;                // MCLK: no master clock source yet
        gpo[5] = i2s_sclk;
      end
      if (uart_on)
        gpo[6] = uart_sdatao_oe_n | uart_sdata_out;
    end
  end

/*******************************************************************************
  Bidirectional pins
*******************************************************************************/
  always @ (*)
  begin
    pin_out = 8'h00;
    pin_oe  = 8'h00;
    if (usb_on)
    begin
      // The PHY owns the data bus while ULPI_DIR is high
      pin_out = ulpi_data_out;
      pin_oe   = {8{ulpi_data_oe & ~gpi[0]}};
    end
    else if (eth_on)
    begin
      pin_out[0] = eth_mdio_out;
      pin_oe[0]  = eth_mdio_oe;
    end
    else
    begin
      if (spi_on)
      begin
        pin_out[0] = spi_sdata_out;
        pin_oe[0]  = ~spi_sdatao_oe_n;
      end
      if (i2c_on)
      begin
        // Open drain: only ever pull low
        pin_out[1] = 1'b0;
        pin_oe[1]  = ~i2c_sdatao_oe_n & ~i2c_sdata_out;
      end
      if (i2s_on)
      begin
        pin_out[3] = i2s_sdata_out;
        pin_oe[3]  = ~i2s_sdatao_oe_n;
      end
    end
  end

  // One output enable and one drive value per pin: the A_D bus read data
  // while prog = 1, the protocol pins otherwise
  assign gpio_oe  = prog ? {8{ad_oe}} : pin_oe;
  assign gpio_out = prog ? ad_data    : pin_out;

/*******************************************************************************
  Input pins. Inputs of interfaces that are not connected idle high (serial)
  or low (Ethernet/USB).
*******************************************************************************/
  assign spi_sdata_in  = (spi_on  & ~prog) ? gpio_in[0] : 1'b1;
  assign i2c_sdata_in  = (i2c_on  & ~prog) ? gpio_in[1] : 1'b1;
  assign i2s_sdata_in  = (i2s_on  & ~prog) ? gpio_in[2] : 1'b1;
  assign uart_sdata_in = uart_on ? gpi[0] : 1'b1;  // gpi is not the A_D bus

  // Ethernet (RMII) inputs
  assign eth_crs_dv  = eth_on & gpi[0];
  assign eth_rx_d    = eth_on ? gpi[2:1] : 2'b00;
  assign eth_rx_dv   = eth_on & gpi[3];
  assign eth_mdio_in = eth_on & ~prog & gpio_in[0];
  assign eth_rx_er   = eth_on & ~prog & gpio_in[1];

  // USB (ULPI) inputs
  assign ulpi_dir     = usb_on & gpi[0];
  assign ulpi_rst     = usb_on & gpi[1];
  assign ulpi_data_in = (usb_on & ~prog) ? gpio_in : 8'h00;

 endmodule
