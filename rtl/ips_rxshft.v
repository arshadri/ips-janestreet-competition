 module ips_rxshft (
   // input
        clk,                          // from top
        rst_n,                        // from top

        load,                         // from ips_seq
        rx_en,                        // from ips_seq
        shft_size,                    // from ips_regs
        clk_pol,                      // from ips_regs
        lsbfirst,                     // from ips_regs
        rx_clkedge,                   // from ips_regs
        rx_rst,                       // from ips_regs
        uart_md,                      // from ips_regs
        uart_wl,                      // from ips_regs
        uart_sbit,                    // from ips_regs
        par_evn_odd,                  // from ips_regs
        i2c_md,                       // from ips_thread, I2C master mode
        spi_md,                       // from ips_thread, SPI master mode
        par_en,                       // from ips_regs
        clkgen_div,                   // from ips_regs, UART bit timing
        rx_posedge,                   // from ips_clkgen
        rx_negedge,                   // from ips_clkgen
        sdata_in,                     // from iocell

   // output
        rx_sdone,                     // to ips_seq
        rx_data                       // to ips_regs
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock
  input         rst_n;                // System reset

  input         load;                 // Load data size
  input         rx_en;                // Receive enable
  input   [1:0] shft_size;            // Data Shift size
  input         clk_pol;              // Serial clock polarity
  input         lsbfirst;             // Data LSB first
  input         rx_clkedge;           // Receive data clock edge
  input         rx_rst;               // Receive shift register rst
  input         rx_posedge;           // Receive data on positive edge
  input         rx_negedge;           // Receive data on negative edge
  input         sdata_in;             // Serial data in
  input         uart_md;              // UART mode
  input   [1:0] uart_wl;              // UART word length (5,6,7,8 bits)
  input         uart_sbit;            // UART stop bits (1,1.5,2)
  input         par_evn_odd;          // Parity even or odd
  input         par_en;               // Parity enable
  input  [31:0] clkgen_div;           // CLKGEN_VAL: half a bit - 1 (UART)
  input         i2c_md;               // I2C master mode
  input         spi_md;               // SPI master mode
/*******************************************************************************
  outputs
*******************************************************************************/
  output        rx_sdone;             // Receive shift done
  output [31:0] rx_data;              // Receive data

/*******************************************************************************
  wires
*******************************************************************************/
  logic         rx_sdone;             // Receive shift done

  logic         shft_en;              // Shift register enable
  logic         ur_busy;              // UART: receiving a frame
  logic  [16:0] ur_cnt;               // UART: clocks to the next sample
  logic         ur_tick;              // UART: sample point reached
  logic         ur_first;             // UART: next sample is the start bit
  logic         ur_glitch;            // UART: start bit gone at its middle
  logic  [31:0] ur_sh;                // UART: frame samples, data at bit 0
  logic   [3:0] ur_wl;                // UART: data bits (5 to 8)
  logic   [7:0] ur_dat;               // UART: data bits of the frame
  logic         ur_perr;              // UART: parity bit wrong
  logic         ur_ferr;              // UART: a stop bit was 0
  logic  [31:0] rx_data;              // Receive data
  logic  [31:0] shft_reg;             // Shift register
  logic   [5:0] shft_ctr;             // Shift counter
  logic   [1:0] shft_size_s;          // Shift size delayed
  logic   [5:0] uart_shft_ctr;        // UART Shift counter
  logic   [7:0] uart_data;            // UART Data
  logic         uart_parity;          // UART parity
  logic  [31:0] rx_data_loc;          // Receive data

/*******************************************************************************
  IPS Receive shift register
*******************************************************************************/
  always @ (*)
  begin
    case ({clk_pol,rx_clkedge})
      {1'b0,1'b0}:shft_en = rx_en & rx_posedge; //spi mode 0
      {1'b1,1'b1}:shft_en = rx_en & rx_posedge; //spi mode 3
      {1'b0,1'b1},                                       //spi mode 1
      {1'b1,1'b0}:shft_en = rx_en & rx_negedge; //spi mode 2
    endcase
    // I2C: sample SDA on the rising edge of SCL (rx_negedge is the clock
    // generator's rising-edge pulse)
    if (i2c_md)
      shft_en = rx_en & rx_negedge;
    // SPI master (see ips_txshft): sample on the leading edge (clock
    // generator falling, rx_posedge) for CPHA = 0, on the trailing edge
    // (rising, rx_negedge) for CPHA = 1
    if (spi_md)
      shft_en = rx_en & (rx_clkedge ? rx_negedge : rx_posedge);
    // UART: the receiver below runs on its own and takes one sample in the
    // middle of every bit (start, data, parity, stop)
    if (uart_md)
      shft_en = ur_tick & ~ur_glitch;
  end

/*******************************************************************************
  UART receiver, always on while CFG uart_md is set; no micro-code needed.
  Bit timing comes from CLKGEN_VAL, as for the transmitter: half a bit is
  CLKGEN_VAL + 1 clocks, a bit 2 * (CLKGEN_VAL + 1) (CLKGEN_VAL up to 0xFFFF).
  The line (sdata_in, already synchronised) going low starts a frame; half a
  bit later it must still be low (else a glitch, ignored), then a sample is
  taken every bit. After the last stop-bit sample the frame goes to the
  receive FIFO and the receiver waits for the next start bit.
*******************************************************************************/
  assign ur_tick   = ur_busy & (ur_cnt == 17'd0);
  assign ur_first  = (shft_ctr == uart_shft_ctr);
  assign ur_glitch = ur_first & sdata_in;

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      ur_busy <= 1'b0;
      ur_cnt  <= 17'd0;
    end
    else if (rx_rst | ~uart_md)
      ur_busy <= 1'b0;
    else if (~ur_busy)
    begin
      if (~sdata_in)                  // start bit: wait half a bit
      begin
        ur_busy <= 1'b1;
        ur_cnt  <= {1'b0, clkgen_div[15:0]};
      end
    end
    else if (rx_sdone | (ur_tick & ur_glitch))
      ur_busy <= 1'b0;                // frame done, or a glitch
    else if (ur_tick)
      ur_cnt  <= {clkgen_div[15:0], 1'b1};  // a full bit to the next sample
    else
      ur_cnt  <= ur_cnt - 1'b1;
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
                            uart_data = {3'b000,rx_data_loc[4:0]};
                          end
      {2'b01,1'b0,1'b0} : begin //6-bit data, 1-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = 1'b1;
                            uart_data = {2'b00,rx_data_loc[5:0]};
                          end
      {2'b10,1'b0,1'b0} : begin //7-bit data, 1-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = 1'b1;
                            uart_data = {1'b0,rx_data_loc[6:0]};
                          end
      {2'b11,1'b0,1'b0} : begin //8-bit data, 1-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = 1'b1;
                            uart_data = rx_data_loc[7:0];
                          end
      {2'b00,1'b1,1'b0} : begin //5-bit data, 2-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = 1'b1;
                            uart_data = {3'b000,rx_data_loc[4:0]};
                          end
      {2'b01,1'b1,1'b0} : begin //6-bit data, 2-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = 1'b1;
                            uart_data = {2'b00,rx_data_loc[5:0]};
                          end
      {2'b10,1'b1,1'b0} : begin //7-bit data, 2-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = 1'b1;
                            uart_data = {1'b0,rx_data_loc[6:0]};
                          end
      {2'b11,1'b1,1'b0} : begin //8-bit data, 2-stop bit
                            uart_shft_ctr = 6'd11;
                            uart_parity = 1'b1;
                            uart_data = rx_data_loc[7:0];
                          end
      {2'b00,1'b0,1'b1} : begin //5-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd8;
                            uart_parity = par_evn_odd ? ^rx_data_loc[4:0] : ~^rx_data_loc[4:0];
                            uart_data = {3'b000,rx_data_loc[4:0]};
                          end
      {2'b01,1'b0,1'b1} : begin //6-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd9;
                            uart_parity = par_evn_odd ? ^rx_data_loc[5:0] : ~^rx_data_loc[5:0];
                            uart_data = {2'b00,rx_data_loc[5:0]};
                          end
      {2'b10,1'b0,1'b1} : begin //7-bit data, 1-par, 1-stop bit
                            uart_shft_ctr = 6'd10;
                            uart_parity = par_evn_odd ? ^rx_data_loc[6:0] : ~^rx_data_loc[6:0];
                            uart_data = {1'b0,rx_data_loc[6:0]};
                          end
      {2'b11,1'b0,1'b1} : begin //8-bit data, 1-par, 1-stop bit 
                            uart_shft_ctr = 6'd11;
                            uart_parity = par_evn_odd ? ^rx_data_loc[7:0] : ~^rx_data_loc[7:0];
                            uart_data = rx_data_loc[7:0];
                          end
      {2'b00,1'b1,1'b1} : begin //5-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd9;
                            uart_parity = par_evn_odd ? ^rx_data_loc[4:0] : ~^rx_data_loc[4:0];
                            uart_data = {3'b000,rx_data_loc[4:0]};
                          end
      {2'b01,1'b1,1'b1} : begin //6-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd10;
                            uart_parity = par_evn_odd ? ^rx_data_loc[5:0] : ~^rx_data_loc[5:0];
                            uart_data = {2'b00,rx_data_loc[5:0]};
                          end
      {2'b10,1'b1,1'b1} : begin //7-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd11;
                            uart_parity = par_evn_odd ? ^rx_data_loc[6:0] : ~^rx_data_loc[6:0];
                            uart_data = {1'b0,rx_data_loc[6:0]};
                          end
      {2'b11,1'b1,1'b1} : begin //8-bit data, 1-par, 2-stop bit 
                            uart_shft_ctr = 6'd12;
                            uart_parity = par_evn_odd ? ^rx_data_loc[7:0] : ~^rx_data_loc[7:0];
                            uart_data = rx_data_loc[7:0];
                          end
      default: begin uart_shft_ctr = 6'd0; uart_data = rx_data_loc[12:0];end
    endcase
  end
  
  // I2C: done after the 9th sample (8 data bits and the ACK bit)
  // SPI: done after the 8th sample
  // UART: done after the last sample of the frame (stop bit)
  assign rx_sdone = (i2c_md | spi_md | uart_md) ? (shft_ctr == 6'd0) :
                   (((shft_ctr == 6'd0) & ~rx_clkedge & ~uart_md) //spi mode0 & 3
                  | ((shft_ctr == 6'd0) & rx_clkedge & rx_negedge & ~uart_md)
                  | ((shft_ctr == 6'd0) & ~clk_pol & rx_posedge & uart_md));

  // Counter for counting the clock divider value
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      shft_ctr <= 6'h3f;
    else if (rx_rst)
      shft_ctr <= 6'h3f;
    else if (i2c_md | spi_md)         // I2C: 9, SPI: 8 samples per byte
    begin                             // while RXS_EN is on
      if (~rx_en)
        shft_ctr <= i2c_md ? 6'd9 : 6'd8;
      else if (rx_sdone)
        shft_ctr <= 6'h3f;
      else if (shft_en & (shft_ctr != 6'h3f))
        shft_ctr <= shft_ctr - 1'b1;
    end
    else if (uart_md)                 // UART: one frame of samples, then
    begin                             // ready for the next frame
      if (load | rx_sdone)
        shft_ctr <= uart_shft_ctr;
      else if (shft_en)
        shft_ctr <= shft_ctr - 1'b1;
    end
    else if (rx_sdone)
      shft_ctr <= 6'h3f;
    //else if (load & rx_en)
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

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      shft_size_s <= 2'h0;
    else if (rx_rst)
      shft_size_s <= 2'h0;
    else if (rx_sdone)
      shft_size_s <= 2'h0;
    //else if (load & rx_en)
    else if (load)
      shft_size_s <= shft_size;
  end

  // Shift Register
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      shft_reg <= 32'h0000_0000;
    else if (rx_rst)
      shft_reg <= 32'h0000_0000;
    else if (shft_en & uart_md)       // UART: LSB first, shift right
      shft_reg <= {sdata_in, shft_reg[31:1]};
    else if (shft_en)
      shft_reg <= {shft_reg[30:0], sdata_in};
  end

  // Receive data aligned properly based on shift amount and MSB first
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      rx_data_loc <= 32'h0000_0000;
    else if (rx_rst)
      rx_data_loc <= 32'h0000_0000;
    else if (rx_sdone & uart_md)
      // UART: [7:0] data, [8] framing error, [9] parity error
      rx_data_loc <= {22'h0, ur_perr, ur_ferr, ur_dat};
    else if (rx_sdone & i2c_md)
      // I2C: [7:0] = data byte, [8] = ACK bit (0 = acknowledged)
      rx_data_loc <= {23'h0, shft_reg[0], shft_reg[8:1]};
    else if (rx_sdone)
    begin
      casex ({uart_md,lsbfirst,shft_size_s})
        {1'b0,1'b1,2'b00}: // Byte data size
          rx_data_loc <= {4{shft_reg[0], shft_reg[1],
                        shft_reg[2], shft_reg[3], shft_reg[4],
                        shft_reg[5], shft_reg[6], shft_reg[7]}};
        {1'b0,1'b1,2'b01}:
          rx_data_loc <= {2{shft_reg[0], shft_reg[1],
                        shft_reg[2], shft_reg[3], shft_reg[4],
                        shft_reg[5], shft_reg[6], shft_reg[7],
                        shft_reg[8], shft_reg[9], shft_reg[10],
                        shft_reg[11], shft_reg[12],
                        shft_reg[13], shft_reg[14],
                        shft_reg[15]}};
        {1'b0,1'b1,2'b10}:
          rx_data_loc <= {8'h00, shft_reg[0], shft_reg[1],
                      shft_reg[2], shft_reg[3], shft_reg[4],
                      shft_reg[5], shft_reg[6], shft_reg[7],
                      shft_reg[8], shft_reg[9], shft_reg[10],
                      shft_reg[11], shft_reg[12],
                      shft_reg[13], shft_reg[14],
                      shft_reg[15], shft_reg[16],
                      shft_reg[17], shft_reg[18],
                      shft_reg[19], shft_reg[20],
                      shft_reg[21], shft_reg[22],
                      shft_reg[23]};
        {1'b0,1'b1,2'b11}:
          rx_data_loc <= {shft_reg[0], shft_reg[1], shft_reg[2],
                      shft_reg[3], shft_reg[4], shft_reg[5],
                      shft_reg[6], shft_reg[7], shft_reg[8],
                      shft_reg[9], shft_reg[10],
                      shft_reg[11], shft_reg[12],
                      shft_reg[13], shft_reg[14],
                      shft_reg[15], shft_reg[16],
                      shft_reg[17], shft_reg[18],
                      shft_reg[19], shft_reg[20],
                      shft_reg[21], shft_reg[22],
                      shft_reg[23], shft_reg[24],
                      shft_reg[25], shft_reg[26],
                      shft_reg[27], shft_reg[28],
                      shft_reg[29], shft_reg[30],
                      shft_reg[31]};
        {1'b0,1'b0,2'b00}: // Byte data size
          rx_data_loc <= {4{shft_reg[7:0]}};
        {1'b0,1'b0,2'b01}: // Half word size
          rx_data_loc <= {2{shft_reg[7:0], shft_reg[15:8]}};
        {1'b0,1'b0,2'b10}: // 24-bit size
          rx_data_loc <= {8'h00,shft_reg[7:0], shft_reg[15:8],
                      shft_reg[23:16]};
        {1'b0,1'b0,2'b11}: // Word read
          rx_data_loc <= {shft_reg[7:0], shft_reg[15:8],
                      shft_reg[23:16], shft_reg[31:24]};
        {1'b1,1'b1,2'b??}: // UART mode
          rx_data_loc <= {4{shft_reg[7:0]}};
        default:       rx_data_loc <= shft_reg;
      endcase
    end
  end
  
/*******************************************************************************
  UART frame checks. The frame's N samples (start, data, parity, stop) sit
  in shft_reg[31:32-N]: shifting by 33 - N puts the first data bit at bit 0
  and the parity bit (if any) just above the data. The last sample (bit 31)
  is the stop bit; with 2 stop bits bit 30 is the first one.
  Parity: CFG par_evn_odd = 1 even, 0 odd (as the transmitter).
*******************************************************************************/
  assign ur_sh   = shft_reg >> (6'd33 - uart_shft_ctr);
  assign ur_wl   = {2'b00, uart_wl} + 4'd5;
  assign ur_dat  = ur_sh[7:0] & ~(8'hFF << ur_wl);
  assign ur_perr = par_en & (ur_sh[{1'b0, ur_wl}] ^ (par_evn_odd ? ^ur_dat : ~^ur_dat));
  assign ur_ferr = ~shft_reg[31] | (uart_sbit & ~shft_reg[30]);

  // UART: DATAR[7:0] = byte, [8] = framing error, [9] = parity error
  assign rx_data = uart_md ? {22'h0, rx_data_loc[9:8], uart_data[7:0]} : rx_data_loc;

 endmodule
