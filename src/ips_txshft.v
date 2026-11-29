 module ips_txshft (
   // input
        clk,                          // from top
        rst_n,                        // from top

        load,                         // from ips_seq
        tx_en,                        // from ips_seq
        shft_size,                    // from ips_regs
        clk_pol,                      // from ips_regs
        lsbfirst,                     // from ips_regs
        tx_clkedge,                   // from ips_regs
        tx_rst,                       // from ips_regs
        tx_data,                      // from ips_regs
        uart_md,                      // from ips_regs
        uart_wl,                      // from ips_regs
        uart_sbit,                    // from ips_regs
        par_evn_odd,                  // from ips_regs
        par_en,                       // from ips_regs
        i2c_md,                       // from ips_thread, I2C master mode
        spi_md,                       // from ips_thread, SPI master mode
        tx_posedge,                   // from ips_clkgen
        tx_negedge,                   // from ips_clkgen

   // output
        tx_sdone,                     // to ips_seq
        sdata_out                     // to iocell
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input         load;                 // Load data size
  input         tx_en;                // Transmit enable
  input   [1:0] shft_size;            // Data Shift size
  input         clk_pol;              // Serial clock polarity
  input         lsbfirst;             // Data LSB first
  input         tx_clkedge;           // Transmit data clock edge
  input         tx_rst;               // Transmit shift register rst
  input         tx_posedge;           // Transmit data on positive edge
  input         tx_negedge;           // Transmit data on negative edge
  input  [31:0] tx_data;              // Transmit data  output        i2c_addr_md;          // I2C address mode (7bit, 10bit)
  input         uart_md;              // UART mode
  input   [1:0] uart_wl;              // UART word length (5,6,7,8 bits)
  input         uart_sbit;            // UART stop bits (1,1.5,2)
  input         par_evn_odd;          // Parity even or odd
  input         par_en;               // Parity enable
  input         i2c_md;               // I2C master mode
  input         spi_md;               // SPI master mode

/*******************************************************************************
  outputs
*******************************************************************************/
  output        tx_sdone;             // Transmit shift done
  output        sdata_out;            // Serial data out

/*******************************************************************************
  wires
*******************************************************************************/
  logic         tx_sdone;             // Transmit shift done
  logic         sdata_out;            // Serial data out

  logic         shft_en;              // Shift register enable
  logic         spi_first;            // SPI: first leading edge of the byte
  logic  [31:0] shft_reg;             // Shift register
  logic   [5:0] shft_ctr;             // Shift counter
  logic   [5:0] uart_shft_ctr;        // UART Shift counter
  logic  [12:0] uart_data;            // UART Data
  logic         uart_parity;          // UART parity

/*******************************************************************************
  IPS Transmit shift register
*******************************************************************************/
  always @ (*)
  begin
    case ({clk_pol,tx_clkedge})
      {1'b0,1'b0}:shft_en = tx_en & tx_posedge; //spi mode 0
      {1'b1,1'b1}:shft_en = tx_en & tx_posedge; //spi mode 3
      {1'b0,1'b1},                                       //spi mode 1
      {1'b1,1'b0}:shft_en = tx_en & tx_negedge; //spi mode 2
    endcase
    // I2C: data changes while SCL is low, so shift on the falling edge
    // (tx_posedge is the clock generator's falling-edge pulse)
    if (i2c_md)
      shft_en = tx_en & tx_posedge;
    // SPI master: the clock generator idles high, so the leading edge is
    // its falling edge (tx_posedge) and the trailing edge its rising edge
    // (tx_negedge) in every mode; CPOL only inverts the SCK pin.
    // CPHA = 0 (tx_clkedge = 0): shift on the trailing edge.
    // CPHA = 1: shift on the leading edge, except the first one of the
    // byte (bit 7 is already on the line from the load).
    if (spi_md)
      shft_en = tx_clkedge ? (tx_en & tx_posedge & ~spi_first)
                           : (tx_en & tx_negedge);
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      spi_first <= 1'b0;
    else if (tx_rst)
      spi_first <= 1'b0;
    else if (load)
      spi_first <= 1'b1;
    else if (tx_en & tx_posedge)
      spi_first <= 1'b0;
  end

// For UART mode, based on word length, stop bits, start bit and parity
// enable calculate the shift size.
// Also calculate the data to be transmitted based on the above 
// parameters . This is loaded into the shift register.
// The one at bit 0, is so that by default UART TX is high,
  always @ (*) 
  begin
    case ({uart_wl,uart_sbit,par_en})
      {2'b00,1'b0,1'b0} : begin //5-bit data, 1-stop bit
                            uart_shft_ctr = 6'd7;
                            uart_parity = 1'b1;
                            uart_data = {3'b111,1'b1,uart_parity,tx_data[4:0],1'b0,1'b1};
                          end
      {2'b01,1'b0,1'b0} : begin //6-bit data, 1-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = 1'b1;
                            uart_data = {2'b11,1'b1,uart_parity,tx_data[5:0],1'b0,1'b1};
                          end
      {2'b10,1'b0,1'b0} : begin //7-bit data, 1-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = 1'b1;
                            uart_data = {1'b1,1'b1,uart_parity,tx_data[6:0],1'b0,1'b1};
                          end
      {2'b11,1'b0,1'b0} : begin //8-bit data, 1-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = 1'b1;
                            uart_data = {1'b1,uart_parity,tx_data[7:0],1'b0,1'b1};
                          end
      {2'b00,1'b1,1'b0} : begin //5-bit data, 2-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = 1'b1;
                            uart_data = {2'b11,2'b11,uart_parity,tx_data[4:0],1'b0,1'b1};
                          end
      {2'b01,1'b1,1'b0} : begin //6-bit data, 2-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = 1'b1;
                            uart_data = {1'b1,2'b11,uart_parity,tx_data[5:0],1'b0,1'b1};
                          end
      {2'b10,1'b1,1'b0} : begin //7-bit data, 2-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = 1'b1;
                            uart_data = {2'b11,uart_parity,tx_data[6:0],1'b0,1'b1};
                          end
      {2'b11,1'b1,1'b0} : begin //8-bit data, 2-stop bit
                            uart_shft_ctr = 6'd11;
                            uart_parity = 1'b1;
                            uart_data = {1'b1,uart_parity,tx_data[7:0],1'b0,1'b1};
                          end
      {2'b00,1'b0,1'b1} : begin //5-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = par_evn_odd ? ^tx_data[4:0] : ~^tx_data[4:0];
                            uart_data = {4'b1111,1'b1,uart_parity,tx_data[4:0],1'b0,1'b1};
                          end
      {2'b01,1'b0,1'b1} : begin //6-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = par_evn_odd ? ^tx_data[5:0] : ~^tx_data[5:0];
                            uart_data = {3'b111,1'b1,uart_parity,tx_data[5:0],1'b0,1'b1};
                          end
      {2'b10,1'b0,1'b1} : begin //7-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = par_evn_odd ? ^tx_data[6:0] : ~^tx_data[6:0];
                            uart_data = {2'b11,1'b1,uart_parity,tx_data[6:0],1'b0,1'b1};
                          end
      {2'b11,1'b0,1'b1} : begin //8-bit data, 1-par, 1-stop bit 
                            uart_shft_ctr = 6'd11;
                            uart_parity = par_evn_odd ? ^tx_data[7:0] : ~^tx_data[7:0];
                            uart_data = {1'b1,1'b1,uart_parity,tx_data[7:0],1'b0,1'b1};
                          end
      {2'b00,1'b1,1'b1} : begin //5-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd9;
                            uart_parity = par_evn_odd ? ^tx_data[4:0] : ~^tx_data[4:0];
                            uart_data = {3'b111,2'b11,uart_parity,tx_data[4:0],1'b0,1'b1};
                          end
      {2'b01,1'b1,1'b1} : begin //6-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd10;
                            uart_parity = par_evn_odd ? ^tx_data[5:0] : ~^tx_data[5:0];
                            uart_data = {2'b11,2'b11,uart_parity,tx_data[5:0],1'b0,1'b1};
                          end
      {2'b10,1'b1,1'b1} : begin //7-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd11;
                            uart_parity = par_evn_odd ? ^tx_data[6:0] : ~^tx_data[6:0];
                            uart_data = {1'b1,2'b11,uart_parity,tx_data[6:0],1'b0,1'b1};
                          end
      {2'b11,1'b1,1'b1} : begin //8-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd12;
                            uart_parity = par_evn_odd ? ^tx_data[7:0] : ~^tx_data[7:0];
                            uart_data = {2'b11,uart_parity,tx_data[7:0],1'b0,1'b1};
                          end
      default: begin uart_shft_ctr = 6'd0; uart_data = tx_data[12:0];end
    endcase
  end

  // I2C: a 9-bit frame (8 data bits, MSB first, then the ACK slot) is done
  // at the falling edge that ends the 9th clock
  // SPI master: a byte is done at its 8th trailing edge (SCK back at idle)
  assign tx_sdone = i2c_md ? ((shft_ctr == 6'd1) & shft_en) :
                    spi_md ? ((shft_ctr == 6'd1) & tx_en & tx_negedge) :
                    (((shft_ctr == 6'd0) & ~clk_pol &
                      tx_negedge & tx_clkedge & ~uart_md)       //spi mode0
                   | ((shft_ctr == 6'd1) & ~clk_pol &
                      tx_negedge & ~tx_clkedge & ~uart_md)      //spi mode1
                   | ((shft_ctr == 6'd1) & clk_pol &
                      tx_posedge & ~tx_clkedge & ~uart_md)      //spi mode2
                   | ((shft_ctr == 6'd1) & clk_pol &
                      tx_negedge & tx_clkedge & ~uart_md)      // spi mode 3
                   | ((shft_ctr == 6'd0) & ~clk_pol &
                      tx_posedge & uart_md)                   //not spi mode
                    );    

  // Counter for counting the clock divider value
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      shft_ctr <= 6'h3f;
    else if (tx_rst)
      shft_ctr <= 6'h3f;
    else if (tx_sdone)
      shft_ctr <= 6'h3f;
    else if (load & i2c_md)
      shft_ctr <= 6'd9;
    else if (load & spi_md)
      shft_ctr <= 6'd8;
    else if (spi_md)                  // SPI: count trailing edges
    begin
      if (tx_en & tx_negedge & (shft_ctr != 6'h3f))
        shft_ctr <= shft_ctr - 1'b1;
    end
    else if (load)
    begin
      casex ({uart_md,shft_size})
        {1'b0,2'h0}: shft_ctr <= 6'd8;
        {1'b0,2'h1}: shft_ctr <= 6'd16;
        {1'b0,2'h2}: shft_ctr <= 6'd24;
        {1'b0,2'h3}: shft_ctr <= 6'd32;
        {1'b1,2'b??}: shft_ctr <= uart_shft_ctr;
      endcase
    end
    else if (shft_en)
      shft_ctr <= shft_ctr - 1'b1;
  end

  // Transmit data aligned properly based on shift amount and MSB first
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      shft_reg <= 32'h0000_0000;
    else if (tx_rst)
      shft_reg <= 32'h0000_0000;
    else if (tx_sdone)
      // UART: idle at 1 (mark). Clearing to 0 drove the line low for a
      // clock after the stop bit, before the micro-code turned SDOE off,
      // which a receiver can take for a start bit.
      shft_reg <= uart_md ? 32'hFFFF_FFFF : 32'h0000_0000;
    else if (load & i2c_md)
      // I2C: tx_data[7:0] MSB first, then tx_data[8] in the ACK slot
      // (1 = release SDA, 0 = master ACK)
      shft_reg <= {23'h0, tx_data[8], tx_data[0], tx_data[1], tx_data[2],
                   tx_data[3], tx_data[4], tx_data[5], tx_data[6],
                   tx_data[7]};
    else if (load)
    begin
      casex ({uart_md,lsbfirst,shft_size})
        {1'b0,1'b0,2'b00}:
          shft_reg <= {24'h00_0000, tx_data[0], tx_data[1],
                       tx_data[2], tx_data[3], tx_data[4],
                       tx_data[5], tx_data[6], tx_data[7]};
        {1'b0,1'b0,2'b01}:
          shft_reg <= {16'h0000, tx_data[0], tx_data[1], tx_data[2],
                       tx_data[3], tx_data[4], tx_data[5],
                       tx_data[6], tx_data[7], tx_data[8],
                       tx_data[9], tx_data[10], tx_data[11],
                       tx_data[12], tx_data[13], tx_data[14],
                       tx_data[15]};
        {1'b0,1'b0,2'b10}:
          shft_reg <= {8'h00, tx_data[0], tx_data[1], tx_data[2],
                       tx_data[3], tx_data[4], tx_data[5], tx_data[6],
                       tx_data[7], tx_data[8], tx_data[9],
                       tx_data[10], tx_data[11], tx_data[12],
                       tx_data[13], tx_data[14], tx_data[15],
                       tx_data[16], tx_data[17], tx_data[18],
                       tx_data[19], tx_data[20], tx_data[21],
                       tx_data[22], tx_data[23]};
        {1'b0,1'b0,2'b11}:
          shft_reg <= {tx_data[0], tx_data[1], tx_data[2], tx_data[3],
                       tx_data[4], tx_data[5], tx_data[6],
                       tx_data[7], tx_data[8], tx_data[9],
                       tx_data[10], tx_data[11], tx_data[12],
                       tx_data[13], tx_data[14], tx_data[15],
                       tx_data[16], tx_data[17], tx_data[18],
                       tx_data[19], tx_data[20], tx_data[21],
                       tx_data[22], tx_data[23], tx_data[24],
                       tx_data[25], tx_data[26], tx_data[27],
                       tx_data[28], tx_data[29], tx_data[30],
                       tx_data[31]};
// For UART mode, only lsbfirst is valid and shft_size is dont care.
        {1'b1,1'b1,2'b??}:
          shft_reg <= {19'h0,uart_data[12:0]};
        default: shft_reg <= tx_data;
      endcase
    end
    else if (shft_en)
      shft_reg <= shft_reg >> 1'b1;
  end

  // Serial data out
  assign sdata_out = shft_reg[0];

 endmodule
