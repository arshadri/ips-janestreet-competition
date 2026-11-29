  // IPS Opcode defines
  `define IPS_NOP           3'b000
  `define IPS_SAMP          3'b001
  `define IPS_CMPI          3'b011
  `define IPS_JUMP          3'b100
  `define IPS_JUMPC         3'b101

  // IPS word bits
  `define IPS_OPC_BITS      31:29
  `define IPS_JADDR_BITS    28:21  

  // IPS flag bits
  // Input flags, bits 20:16: the events a CMPI waits for and a JUMPC
  // branches on (each one only counts when its bit is set in the word)
  `define IPS_TXS_SEN_BIT   20    // transmit shift edge (SCL falling)
  `define IPS_CLKPL_BIT     19    // serial clock pulse
  `define IPS_TCTIM_BIT     18    // timer terminal count
  `define IPS_TXS_DN_BIT    17    // transmit shift done
  `define IPS_RXS_DN_BIT    16    // receive shift done
  // Output flags, bits 15:4: driven while the word is executed
  `define IPS_BSY_BIT       15    // sequencer busy
  `define IPS_IRQ_BIT       14    // interrupt request
  `define IPS_LDTIM_BIT     13    // load the timer
  `define IPS_CLKGEN_EN_BIT 12    // clock generator enable
  `define IPS_TXS_EN_BIT    11    // transmit shift enable
  `define IPS_RXS_EN_BIT    10    // receive shift enable
  `define IPS_PAR_MD_BIT    09    // parity mode (not used yet)
  `define IPS_SDOE_BIT      08
  `define IPS_SDIE_BIT      07
  `define IPS_SCLKOE_BIT    06
  `define IPS_SFRM_BIT      05
  `define IPS_SFRMOE_BIT    04
  // Level condition, bits 3:0 (the old IFCO field): [2:0] selects a level
  // that CMPI waits for / JUMPC branches on together with the input flags,
  // [3] inverts it. 0 = no level condition.
  `define IPS_LCOND_BITS    3:0
  // Word seen by the sequencer before the first micro-code read after reset:
  // SAMP (stay put) with PAR_MD and every serial output disabled
  // (SDOE, SDIE, SCLKOE, SFRM, SFRMOE = 1), no flags, no level condition
  `define IPS_IDLE_WORD     32'h2000_03F0
  `define IPS_LC_INV_BIT    3
  `define IPS_LC_NONE       3'd0  // no level condition
  `define IPS_LC_TXE        3'd1  // nothing to send: TX FIFO and shifter empty
  `define IPS_LC_NACK       3'd2  // I2C: last byte's ACK bit was 1
  `define IPS_LC_NXT9       3'd3  // next byte has DATAT[9] set:
                                  //   I2C: repeated START before it
                                  //   SPI: read byte (data line released)
  `define IPS_LC_RSTN       `IPS_LC_NXT9
  `define IPS_LC_RXL        3'd4  // serial input low (UART start bit),
                                  //   after a 2-flop synchroniser

/*
  // IPS flag bits
  `define IPS_BSY_BIT       19
  `define IPS_IRQ_BIT       18
  `define IPS_LDTIM_BIT     17
  `define IPS_TCTIM_BIT     16
  `define IPS_CLK           15
  `define IPS_CLKGEN_EN_BIT 14
  `define IPS_START         13

  // IPS input/output word bit
  `define IPS_SDO_BIT       12
  `define IPS_SDOE_BIT      11
  `define IPS_SCLK_BIT      10
  `define IPS_SCLKOE_BIT    09
  `define IPS_SFRM_BIT      08
  `define IPS_SFRMOE_BIT    07
  `define IPS_SDI_BIT       06
  `define IPS_SDIE_BIT      05
  `define IPS_TX_EN_BIT     04
  `define IPS_RX_EN_BIT     03
 */

   // Micro-Code Routine start address
  `define UART_TXADDR         8'h60
  `define UART_RXADDR         8'h70
  `define ETH_TXADDR          8'h08 // Ethernet transmit, thread 3 only
  `define I2C_STOPADDR        8'h38 // I2C master: STOP
  `define I2C_RSTADDR         8'hC0 // I2C master: repeated START + byte
  `define I2C_STARTADDR       8'hC5 // I2C master: START + byte
  `define I2C_BYTEADDR        8'hC8 // I2C master: one byte (9 clocks)
  `define I2C_XFERADDR        8'hD0 // I2C master: whole transfer from FIFO
  `define SPI_XFERADDR        8'hB0 // SPI master: whole transfer from FIFO
  `define SUART_TXADDR        8'h10
  `define OUART_TXADDR        8'h20
  `define SUART_RXADDR        8'h40
  `define OUART_RXADDR        8'h50
  `define SPI_TXADDR          8'h30 //8'h60
  `define I2C_TXADDR          8'h38//8'h70
  `define I2S_TXADDR          8'h80
  `define OWI_TXADDR          8'h90
  `define PROP_TXADDR         8'hA0
  `define SPI_RXADDR          8'hB0
  `define I2C_RXADDR          8'hC0
  `define I2S_RXADDR          8'hD0
  `define OWI_RXADDR          8'hE0
  `define PROP_RXADDR         8'hF0

 /* save for later
  // Micro-Code Routine start address
  `define UART_TXADDR         8'h01
  `define SUART_TXADDR        8'h10
  `define OUART_TXADDR        8'h20
  `define UART_RXADDR         8'h30
  `define SUART_RXADDR        8'h40
  `define OUART_RXADDR        8'h50
  `define SPI_TXADDR          8'h60
  `define I2C_TXADDR          8'h70
  `define I2S_TXADDR          8'h80
  `define OWI_TXADDR          8'h90
  `define PROP_TXADDR         8'hA0
  `define SPI_RXADDR          8'hB0
  `define I2C_RXADDR          8'hC0
  `define I2S_RXADDR          8'hD0
  `define OWI_RXADDR          8'hE0
  `define PROP_RXADDR         8'hF0
*/
  // Control/Status register address map
  `define CFG          6'h0  // Byte address 00
  `define CLKGEN_VAL   6'h1  // Byte address 04
  `define UTRA         6'h2  // Byte address 08
  `define URRA         6'h3  // Byte address 0c
  `define STRA1        6'h4  // Byte address 10
  `define STRA2        6'h5  // Byte address 14
  `define SRRA1        6'h6  // Byte address 18
  `define SRRA2        6'h7  // Byte address 1C
  `define DATAT        6'h8  // Byte address 20
  `define DATAR        6'h9  // Byte address 24
  `define TIMREG       6'ha  // Byte address 28
  `define ERR          6'hc  // Byte address 30
  `define IEN          6'hd  // Byte address 34
  `define ISEN         6'he  // Byte address 38
  `define STAT         6'hf  // Byte address 3C, read only
  `define IPSE         6'h10 // Byte address 40

  // Ethernet MAC registers, thread 3 only (see ips_eth.v)
  `define ETH_CTRL     6'h11 // Byte address 44
  `define ETH_MACL     6'h12 // Byte address 48
  `define ETH_MACH     6'h13 // Byte address 4C
  `define ETH_TXLEN    6'h14 // Byte address 50
  `define ETH_TXDATA   6'h15 // Byte address 54
  `define ETH_RXSTAT   6'h16 // Byte address 58
  `define ETH_RXDATA   6'h17 // Byte address 5C
  `define ETH_RXERR    6'h18 // Byte address 60

  // Interface mode (CFG[23:19], ips_md) selecting the ips_iomux pin map,
  // from docs/protean.xlsx Sheet2. Codes 7/8 are listed there as
  // i2c_mstr_md/i2c_slv_md a second time; they are taken to be I2S.
  `define IPS_MD_NONE      5'd0   // Pins idle
  `define IPS_MD_SPI_MSTR  5'd1   // spi_mstr_md
  `define IPS_MD_SPI_SLV   5'd2   // spi_slv_md
  `define IPS_MD_I2C_MSTR  5'd3   // i2c_mstr_md
  `define IPS_MD_I2C_SLV   5'd4   // i2c_slv_md
  `define IPS_MD_PCM_MSTR  5'd5   // pcm_mstr_md
  `define IPS_MD_PCM_SLV   5'd6   // pcm_slv_md
  `define IPS_MD_I2S_MSTR  5'd7   // listed as i2c_mstr_md
  `define IPS_MD_I2S_SLV   5'd8   // listed as i2c_slv_md
  `define IPS_MD_UART      5'd9   // uart_md
  `define IPS_MD_ETHER     5'd10  // ether_md (RMII)
  `define IPS_MD_USB_HOST  5'd11  // usb_host_md (ULPI)
  `define IPS_MD_USB_TRGT  5'd12  // usbtrgt_md (ULPI)
