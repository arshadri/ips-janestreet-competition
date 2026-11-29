`include "ips_defs.vh"
 module ips_eth #(
        parameter BUF_AW = 10,        // Frame buffer words = 2**BUF_AW,
                                      // half for transmit, half for receive
        parameter NDESC = 8           // Receive frames that can be queued
        ) (
   // input
        clk,                          // from top, 100 MHz
        rst_n,                        // from top

        wr_reg_sel,                   // from ips_axi, this thread
        wr_en,                        // from ips_axi
        wr_addr,                      // from ips_axi, register address
        wr_data,                      // from ips_axi
        rd_reg_sel,                   // from ips_axi, this thread
        rd_en,                        // from ips_axi
        rd_addr,                      // from ips_axi, register address

        tx_start,                     // from ips_seq, TXS_EN micro-code bit
        seq_bsy,                      // from ips_seq, BSY micro-code bit

        crs_dv,                       // from RMII PHY
        rxd,                          // from RMII PHY
        rx_er,                        // from RMII PHY

   // output
        rd_data,                      // to ips_thread read mux
        rd_hit,                       // to ips_thread read mux

        tx_done,                      // to ips_seq, frame sent
        rx_done,                      // to ips_seq, good frame queued

        ref_clk,                      // to RMII PHY, 50 MHz
        tx_en,                        // to RMII PHY
        txd                           // to RMII PHY
        );

/*******************************************************************************
  10/100 Ethernet MAC, RMII, full duplex.

  Clocking: clk must be 50 MHz and is the RMII reference clock; it is
  forwarded to the PHY on ref_clk (or the board feeds the same 50 MHz to
  the PHY). One dibit per clock at 100 Mb/s, one every 10 clocks at
  10 Mb/s.
  Transmit: TXD/TX_EN are launched on the falling edge of clk, so they are
  stable at the PHY's REF_CLK rising edge whatever the pad delay.
  Receive: CRS_DV/RXD/RX_ER go through a 2-flop synchroniser. At 10 Mb/s
  the sample point locks to the middle of each 10-clock dibit (it restarts
  on every change of the receive pins), so the pad and PHY output delays
  do not matter. At 100 Mb/s the pins are sampled every clock, which needs
  the round trip from clk to the PHY and back to stay inside one 20 ns
  period.

  Transmit is run by the thread's micro-code. The host writes the frame
  (destination address to end of payload, no FCS) into ETH_TXDATA, one
  32-bit word at a time with the first wire byte in bits [7:0], writes the
  byte count to ETH_TXLEN and starts the transmit routine. A rising tx_start
  (TXS_EN) sends preamble, SFD, the frame, zero padding up to 60 bytes and
  the FCS. tx_done pulses when TX_EN drops; the routine then waits the
  interframe gap with the thread timer.

  Frame buffer: one single-port RAM (1024 x 32, the IHP macro
  RM_IHPSG13_1P_1024x32 on the ASIC; see ips_eth_spram) holds both the
  transmit buffer (lower half) and the receive ring (upper half). One access
  per clock is granted, in this order: receiver write (the wire cannot
  wait), the transmitter's next word (fetched into a register; at 100 Mb/s
  a byte lasts 4 clocks), the host's ETH_TXDATA word (held in a register
  until written; the host does not load the buffer while a frame is being
  sent) and the read-ahead of the next ETH_RXDATA word. At 100 Mb/s each
  side needs one word every 16 clocks and the host at most one every 10.

  Receive runs on its own while ETH_CTRL.RX_EN is set. Each frame is
  written into a ring buffer. A frame is kept only if its FCS is correct,
  it is 64 to 1522 bytes long, no RX_ER was seen, the buffer had room and
  the destination address passes the filter (own MAC, broadcast, multicast
  with ALLMULTI, anything with PROMISC). Kept frames are queued for the
  host; rejected ones are rewound out of the buffer and counted in
  ETH_RXERR (filtered frames are not counted).

  Host receive: read ETH_RXSTAT; if bit 31 is set, LEN bytes (FCS removed)
  are waiting. Read ceil(LEN/4) words from ETH_RXDATA, then write any value
  to ETH_RXSTAT to release the frame.

  Registers (word address within the thread):
    ETH_CTRL   0x11 RW  [0] RX_EN  [1] PROMISC  [2] ALLMULTI  [3] SPEED10
                        [4] TX_RST (write 1: empty transmit buffer)
                        [5] RX_RST (write 1: drop all received frames)
    ETH_MACL   0x12 RW  MAC bytes 0..3, first wire byte in [7:0]
    ETH_MACH   0x13 RW  MAC bytes 4..5 in [15:0]
    ETH_TXLEN  0x14 RW  [10:0] frame bytes to send; read [31] = MAC
                        sending, [30] = routine running (still in the
                        interframe gap), [27:16] = words in the buffer.
                        Start the next frame only when [31:30] are 0.
    ETH_TXDATA 0x15 W   append a word to the transmit buffer
    ETH_RXSTAT 0x16 R   [31] frame waiting  [23:16] frames waiting
                        [10:0] bytes in the waiting frame (no FCS)
                    W   release the waiting frame
    ETH_RXDATA 0x17 R   next word of the waiting frame
    ETH_RXERR  0x18 R   saturating counts: [7:0] FCS errors,
                        [15:8] no room, [23:16] bad length, [31:24] RX_ER
                    W   clear all counts
*******************************************************************************/

/*******************************************************************************
  inputs
*******************************************************************************/
  input         clk;                  // System clock, 100 MHz
  input         rst_n;                // System reset

  input         wr_reg_sel;           // Register write select, this thread
  input         wr_en;                // Write enable
  input   [4:0] wr_addr;              // Register write address
  input  [31:0] wr_data;              // Write data
  input         rd_reg_sel;           // Register read select, this thread
  input         rd_en;                // Read enable
  input   [4:0] rd_addr;              // Register read address

  input         tx_start;             // Transmit enable from micro-code
  input         seq_bsy;              // Sequencer busy (routine running)

  input         crs_dv;               // RMII carrier sense / data valid
  input   [1:0] rxd;                  // RMII receive data
  input         rx_er;                // RMII receive error

/*******************************************************************************
  outputs
*******************************************************************************/
  output [31:0] rd_data;              // Register read data
  output        rd_hit;               // Last register read was an ETH reg.

  output        tx_done;              // Frame sent
  output        rx_done;              // Good frame queued

  output        ref_clk;              // RMII 50 MHz reference clock (= clk)
  output        tx_en;                // RMII transmit enable
  output  [1:0] txd;                  // RMII transmit data

/*******************************************************************************
  parameters
*******************************************************************************/
  localparam    MIN_DATA = 11'd60;    // Minimum frame bytes before FCS
  localparam    MIN_LEN  = 11'd64;    // Minimum received bytes with FCS
  localparam    MAX_LEN  = 11'd1522;  // Maximum received bytes with FCS
  localparam    CRC_RES  = 32'hDEBB20E3; // CRC register after a good FCS
  localparam    DW       = $clog2(NDESC); // Descriptor pointer width
  localparam    TX_AW    = BUF_AW - 1; // Transmit buffer address width
  localparam    RX_AW    = BUF_AW - 1; // Receive ring address width

  localparam    TX_IDLE  = 3'd0;      // Transmit states
  localparam    TX_PRE   = 3'd1;
  localparam    TX_DATA  = 3'd2;
  localparam    TX_PAD   = 3'd3;
  localparam    TX_FCS   = 3'd4;
  localparam    TX_END   = 3'd5;

  localparam    RX_IDLE  = 2'd0;      // Receive states
  localparam    RX_PRE   = 2'd1;
  localparam    RX_DATA  = 2'd2;

/*******************************************************************************
  wires
*******************************************************************************/
  logic  [31:0] rd_data;              // Register read data
  logic         rd_hit;               // Last register read was an ETH reg.
  logic         tx_done;              // Frame sent
  logic         rx_done;              // Good frame queued
  logic         tx_en;                // RMII transmit enable
  logic   [1:0] txd;                  // RMII transmit data

  // Clocking
  logic   [3:0] tx_slot;              // 10 Mb/s transmit dibit spacing
  logic         tx_stb;               // Drive the next transmit dibit
  logic         rx_stb;               // Sample a receive dibit
  logic         tx_en_q;              // Transmit enable, before the output
  logic   [1:0] txd_q;                // Transmit data, before the output
  logic   [3:0] rx_s1;                // Receive pins, synchroniser stage 1
  logic   [3:0] rx_s2;                // Receive pins, synchroniser stage 2
  logic   [3:0] rx_p;                 // rx_s2 one clock earlier
  logic         crs_s;                // CRS_DV, synchronised
  logic   [1:0] rxd_s;                // RXD, synchronised
  logic         er_s;                 // RX_ER, synchronised
  logic         rx_chg;               // Receive pins changed this clock
  logic   [3:0] rx_ph;                // Clocks into the current 10 Mb/s dibit
  logic   [3:0] rx_ph_now;            // rx_ph, restarted on a change

  // Registers
  logic         rx_on;                // ETH_CTRL.RX_EN
  logic         promisc;              // ETH_CTRL.PROMISC
  logic         allmulti;             // ETH_CTRL.ALLMULTI
  logic         speed10;              // ETH_CTRL.SPEED10
  logic  [47:0] mac;                  // Own MAC address, byte 0 in [7:0]
  logic  [10:0] tx_len;               // ETH_TXLEN
  logic   [7:0] cnt_crc;              // FCS error count
  logic   [7:0] cnt_ovf;              // No room count
  logic   [7:0] cnt_len;              // Bad length count
  logic   [7:0] cnt_rxer;             // RX_ER count

  logic         we_ctrl;              // Register write strobes
  logic         we_macl;
  logic         we_mach;
  logic         we_txlen;
  logic         we_txdata;
  logic         we_rxstat;
  logic         we_rxerr;
  logic         re_rxdata;            // ETH_RXDATA read pops a word
  logic         rd_eth;               // Read address is an ETH register
  logic   [5:0] wa;                   // Write address, `define width
  logic   [5:0] ra;                   // Read address, `define width
  logic         tx_rst;               // Empty the transmit buffer
  logic         rx_rst;               // Drop all received frames

  // Transmit
  logic   [2:0] tx_st;                // Transmit state
  logic         tx_start_d;           // tx_start delayed, for the edge
  logic [TX_AW-1:0] tx_wptr;          // Transmit buffer host write pointer
  logic  [10:0] tx_bidx;              // Frame byte being read from buffer
  logic  [10:0] tx_tot;               // Data and pad bytes sent
  logic   [2:0] tx_cnt;               // Preamble / FCS byte count
  logic   [1:0] tx_dcnt;              // Dibit within the byte
  logic   [5:0] tx_sh;                // Remaining dibits of the byte
  logic  [31:0] tx_crc;               // Transmit CRC
  logic  [31:0] tx_word;              // Transmit word being sent
  logic [TX_AW-1:0] tx_word_addr;     // Buffer address of tx_word
  logic         tx_word_vld;          // tx_word holds a fetched word
  logic [TX_AW-1:0] tx_need;          // Word the transmitter needs
  logic         tx_fetch_req;         // Transmit word fetch wanted
  logic         tx_fetch_go;          // Transmit word fetch granted
  logic         tx_fetch_q;           // Fetch granted last clock
  logic [TX_AW-1:0] tx_fetch_addr;    // Address of that fetch
  logic         tx_hold_v;            // Host word waiting to be written
  logic [TX_AW-1:0] tx_hold_addr;     // Its buffer address
  logic  [31:0] tx_hold_data;         // Its data
  logic         tx_hold_go;           // Host word write granted
  logic   [7:0] tx_byte;              // Next byte to send
  logic         tx_busy;              // A frame is being sent

  // Receive
  logic   [1:0] rx_st;                // Receive state
  logic   [1:0] rx_dpos;              // Dibit within the byte
  logic         rx_crs_ev;            // CRS_DV on the first dibit of a nibble
  logic   [5:0] rx_sh;                // Dibits of the byte so far
  logic   [7:0] rx_byte;              // Completed byte
  logic  [23:0] rx_word;              // Bytes of the word so far
  logic  [10:0] rx_bcnt;              // Bytes received, FCS included
  logic  [31:0] rx_crc;               // Receive CRC
  logic         rx_ucast;             // Destination is the own MAC
  logic         rx_bcast;             // Destination is broadcast
  logic         rx_mcast;             // Destination is multicast
  logic         rx_ersn;              // RX_ER seen in the frame
  logic         rx_ovf;               // Buffer was full
  logic         rx_long;              // Frame longer than MAX_LEN
  logic [RX_AW-1:0] rx_wptr;          // Receive buffer write pointer
  logic [RX_AW-1:0] rx_commit;        // End of the last kept frame
  logic [RX_AW-1:0] rx_base;          // Start of the oldest unreleased frame
  logic [RX_AW-1:0] rx_rptr;          // Host read pointer
  logic         rx_we;                // Receive buffer write
  logic [RX_AW-1:0] rx_waddr;         // Receive buffer write address
  logic  [31:0] rx_wdata;             // Receive buffer write data
  logic  [31:0] rx_pf_data;           // Read-ahead of the next ETH_RXDATA
  logic         rx_pf_vld;            // rx_pf_data is the word at rx_rptr
  logic         rx_pf_req;            // Read-ahead wanted
  logic         rx_pf_go;             // Read-ahead granted
  logic         rx_pf_q;              // Read-ahead granted last clock
  logic         rx_pf_inval;          // rx_rptr moved or its word changed

  // Shared frame buffer port
  logic         ram_en;               // Access
  logic         ram_we;               // Write
  logic [BUF_AW-1:0] ram_addr;        // Address
  logic  [31:0] ram_wdata;            // Write data
  logic  [31:0] ram_rdata;            // Read data, one clock later
  logic         rx_room;              // A word can be written at rx_wptr
  logic         er_now;               // RX_ER on this dibit

  // Receive frame queue
  logic [RX_AW-1:0] dq_end  [0:NDESC-1]; // End pointer of each frame
  logic  [10:0] dq_len  [0:NDESC-1];  // Byte count of each frame
  logic  [DW-1:0] dq_wp;              // Queue write pointer
  logic  [DW-1:0] dq_rp;              // Queue read pointer
  logic    [DW:0] dq_cnt;             // Frames queued
  logic         dq_push;              // Queue a frame
  logic         dq_pop;               // Release a frame
  logic [RX_AW-1:0] dq_push_end;      // End pointer being queued
  logic  [10:0] dq_push_len;          // Byte count being queued

/*******************************************************************************
  CRC-32 (IEEE 802.3), LSB first, one byte
*******************************************************************************/
  function automatic [31:0] crc_byte;
    input [31:0] crc;
    input  [7:0] data;
    integer      k;
    reg     [31:0] c;
  begin
    c = crc;
    for (k = 0; k < 8; k = k + 1)
      c = (c[0] ^ data[k]) ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
    crc_byte = c;
  end
  endfunction

/*******************************************************************************
  RMII clocking: clk is the 50 MHz reference clock (forwarded on ref_clk).
*******************************************************************************/
  assign ref_clk = clk;

  // Transmit: a dibit every clock (100 Mb/s) or every 10th clock (10 Mb/s)
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      tx_slot <= 4'd0;
    else
      tx_slot <= (~speed10 | (tx_slot == 4'd9)) ? 4'd0 : tx_slot + 1'b1;
  end

  assign tx_stb = ~speed10 | (tx_slot == 4'd0);

  // Launch the transmit pins half a clock later, on the falling edge
  always @ (negedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      tx_en <= 1'b0;
      txd   <= 2'b00;
    end
    else
    begin
      tx_en <= tx_en_q;
      txd   <= txd_q;
    end
  end

  // Receive: 2-flop synchroniser on {RX_ER, CRS_DV, RXD}
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rx_s1 <= 4'h0;
      rx_s2 <= 4'h0;
      rx_p  <= 4'h0;
      rx_ph <= 4'd0;
    end
    else
    begin
      rx_s1 <= {rx_er, crs_dv, rxd};
      rx_s2 <= rx_s1;
      rx_p  <= rx_s2;
      rx_ph <= (rx_ph_now == 4'd9) ? 4'd0 : rx_ph_now + 1'b1;
    end
  end

  assign er_s  = rx_s2[3];
  assign crs_s = rx_s2[2];
  assign rxd_s = rx_s2[1:0];

  // 10 Mb/s: a dibit lasts 10 clocks; a change of the pins starts a new one
  // and the dibit is taken 5 clocks in, in its middle
  assign rx_chg    = (rx_s2 != rx_p);
  assign rx_ph_now = rx_chg ? 4'd0 : rx_ph;
  assign rx_stb    = ~speed10 | (rx_ph_now == 4'd5);

/*******************************************************************************
  Register writes
*******************************************************************************/
  assign wa = {1'b0, wr_addr};
  assign ra = {1'b0, rd_addr};

  assign we_ctrl   = wr_en & wr_reg_sel & (wa == `ETH_CTRL);
  assign we_macl   = wr_en & wr_reg_sel & (wa == `ETH_MACL);
  assign we_mach   = wr_en & wr_reg_sel & (wa == `ETH_MACH);
  assign we_txlen  = wr_en & wr_reg_sel & (wa == `ETH_TXLEN);
  assign we_txdata = wr_en & wr_reg_sel & (wa == `ETH_TXDATA);
  assign we_rxstat = wr_en & wr_reg_sel & (wa == `ETH_RXSTAT);
  assign we_rxerr  = wr_en & wr_reg_sel & (wa == `ETH_RXERR);
  assign re_rxdata = rd_en & rd_reg_sel & (ra == `ETH_RXDATA);

  assign tx_rst = we_ctrl & wr_data[4];
  assign rx_rst = we_ctrl & wr_data[5];

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rx_on    <= 1'b0;
      promisc  <= 1'b0;
      allmulti <= 1'b0;
      speed10  <= 1'b0;
      mac      <= 48'h0;
      tx_len   <= 11'd0;
    end
    else
    begin
      if (we_ctrl)
      begin
        rx_on    <= wr_data[0];
        promisc  <= wr_data[1];
        allmulti <= wr_data[2];
        speed10  <= wr_data[3];
      end
      if (we_macl)
        mac[31:0]  <= wr_data;
      if (we_mach)
        mac[47:32] <= wr_data[15:0];
      if (we_txlen)
        tx_len <= wr_data[10:0];
    end
  end

/*******************************************************************************
  Register reads. Registered on rd_en and held, like ips_regs, so the thread
  can pick this data whenever rd_hit is set.
*******************************************************************************/
  assign rd_eth = (ra >= `ETH_CTRL) & (ra <= `ETH_RXERR);

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rd_data <= 32'h0;
      rd_hit  <= 1'b0;
    end
    else if (rd_en & rd_reg_sel)
    begin
      rd_hit <= rd_eth;
      case (ra)
      `ETH_CTRL:   rd_data <= {28'h0, speed10, allmulti, promisc, rx_on};
      `ETH_MACL:   rd_data <= mac[31:0];
      `ETH_MACH:   rd_data <= {16'h0, mac[47:32]};
      `ETH_TXLEN:  rd_data <= {tx_busy, seq_bsy, 2'h0, {(12-TX_AW){1'b0}}, tx_wptr, 5'h0, tx_len};
      `ETH_RXSTAT: rd_data <= {(dq_cnt != 0), 7'h0, {(7-DW){1'b0}}, dq_cnt, 5'h0,
                               dq_len[dq_rp]};
      `ETH_RXDATA: rd_data <= rx_pf_data;
      `ETH_RXERR:  rd_data <= {cnt_rxer, cnt_len, cnt_ovf, cnt_crc};
      default:     rd_data <= 32'h0;
      endcase
    end
  end

/*******************************************************************************
  Transmit buffer: the host writes words, the MAC reads bytes
*******************************************************************************/
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
      tx_wptr <= '0;
    else if (tx_rst | tx_done)
      tx_wptr <= '0;
    else if (we_txdata)
      tx_wptr <= tx_wptr + 1'b1;
  end

  // Host word, held until the shared buffer is free
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      tx_hold_v    <= 1'b0;
      tx_hold_addr <= '0;
      tx_hold_data <= 32'h0;
    end
    else if (we_txdata)
    begin
      tx_hold_v    <= 1'b1;
      tx_hold_addr <= tx_wptr;
      tx_hold_data <= wr_data;
    end
    else if (tx_hold_go)
      tx_hold_v <= 1'b0;
  end

  // Transmit word fetch: one word ahead of the byte being sent
  assign tx_need      = tx_bidx[TX_AW+1:2];
  assign tx_fetch_req = (tx_st != TX_IDLE) & ~tx_fetch_q &
                        (~tx_word_vld | (tx_word_addr != tx_need));

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      tx_fetch_q    <= 1'b0;
      tx_fetch_addr <= '0;
      tx_word       <= 32'h0;
      tx_word_addr  <= '0;
      tx_word_vld   <= 1'b0;
    end
    else
    begin
      tx_fetch_q <= tx_fetch_go;
      if (tx_fetch_go)
        tx_fetch_addr <= tx_need;
      if (tx_fetch_q)
      begin
        tx_word      <= ram_rdata;
        tx_word_addr <= tx_fetch_addr;
        tx_word_vld  <= 1'b1;
      end
      if ((tx_st == TX_IDLE) & tx_start & ~tx_start_d) // new frame
        tx_word_vld <= 1'b0;
    end
  end

/*******************************************************************************
  Transmitter. Each byte is chosen at dibit 0 and sent LSB first.
*******************************************************************************/
  always @ (*)
  begin
    case (tx_st)
    TX_PRE:  tx_byte = (tx_cnt == 3'd7) ? 8'hD5 : 8'h55;
    TX_DATA: tx_byte = tx_word[8*tx_bidx[1:0] +: 8];
    TX_PAD:  tx_byte = 8'h00;
    TX_FCS:  tx_byte = ~tx_crc[8*tx_cnt[1:0] +: 8];
    default: tx_byte = 8'h00;
    endcase
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      tx_st      <= TX_IDLE;
      tx_start_d <= 1'b0;
      tx_busy    <= 1'b0;
      tx_done    <= 1'b0;
      tx_en_q      <= 1'b0;
      txd_q        <= 2'b00;
      tx_bidx    <= 11'd0;
      tx_tot     <= 11'd0;
      tx_cnt     <= 3'd0;
      tx_dcnt    <= 2'd0;
      tx_sh      <= 6'h0;
      tx_crc     <= 32'hFFFF_FFFF;
    end
    else
    begin
      tx_start_d <= tx_start;
      tx_done    <= 1'b0;

      if (tx_st == TX_IDLE)
      begin
        if (tx_start & ~tx_start_d)   // micro-code starts a frame
        begin
          tx_st   <= TX_PRE;
          tx_busy <= 1'b1;
          tx_bidx <= 11'd0;
          tx_tot  <= 11'd0;
          tx_cnt  <= 3'd0;
          tx_dcnt <= 2'd0;
          tx_crc  <= 32'hFFFF_FFFF;
        end
      end
      else if (tx_stb)
      begin
        tx_dcnt <= tx_dcnt + 1'b1;
        if (tx_dcnt != 2'd0)          // rest of the byte
        begin
          txd_q   <= tx_sh[1:0];
          tx_sh <= {2'b00, tx_sh[5:2]};
        end
        else if (tx_st == TX_END)     // last FCS byte has gone
        begin
          tx_en_q   <= 1'b0;
          txd_q     <= 2'b00;
          tx_busy <= 1'b0;
          tx_done <= 1'b1;
          tx_st   <= TX_IDLE;
          tx_dcnt <= 2'd0;
        end
        else                          // start the next byte
        begin
          tx_en_q <= 1'b1;
          txd_q   <= tx_byte[1:0];
          tx_sh <= tx_byte[7:2];
          case (tx_st)
          TX_PRE:
          begin
            tx_cnt <= tx_cnt + 1'b1;
            if (tx_cnt == 3'd7)
            begin
              tx_cnt <= 3'd0;
              tx_st  <= (tx_len == 11'd0) ? TX_PAD : TX_DATA;
            end
          end
          TX_DATA:
          begin
            tx_crc  <= crc_byte(tx_crc, tx_byte);
            tx_bidx <= tx_bidx + 1'b1;
            tx_tot  <= tx_tot + 1'b1;
            if (tx_bidx + 1'b1 >= tx_len)
              tx_st <= (tx_tot + 1'b1 < MIN_DATA) ? TX_PAD : TX_FCS;
          end
          TX_PAD:
          begin
            tx_crc <= crc_byte(tx_crc, tx_byte);
            tx_tot <= tx_tot + 1'b1;
            if (tx_tot + 1'b1 >= MIN_DATA)
              tx_st <= TX_FCS;
          end
          TX_FCS:
          begin
            tx_cnt <= tx_cnt + 1'b1;
            if (tx_cnt == 3'd3)
              tx_st <= TX_END;
          end
          default: ;
          endcase
        end
      end
    end
  end

/*******************************************************************************
  Receiver. Dibits are paired into nibbles: the frame ends when CRS_DV is
  low on both dibits of a nibble (RMII toggles CRS_DV on the first dibit
  while the PHY drains its FIFO). A partial byte at the end is dropped.
*******************************************************************************/
  assign rx_byte = {rxd_s, rx_sh};
  assign er_now  = er_s & crs_s;
  assign rx_room = (rx_wptr + 1'b1) != rx_base;

  // Receive buffer write: a full word as each 4th byte completes, the
  // partial last word at the end of the frame
  always @ (*)
  begin
    rx_we    = 1'b0;
    rx_waddr = rx_wptr;
    rx_wdata = {rx_byte, rx_word};
    if (rx_stb & (rx_st == RX_DATA) & ~rx_ovf & ~rx_long & rx_room)
    begin
      if (rx_dpos[0] & ~crs_s & ~rx_crs_ev)  // end of frame
      begin
        rx_we    = (rx_bcnt[1:0] != 2'd0);
        rx_wdata = {8'h00, rx_word};
      end
      else if ((rx_dpos == 2'd3) & (rx_bcnt[1:0] == 2'd3))
        rx_we = 1'b1;
    end
  end

  always @ (*)
  begin
    dq_push     = 1'b0;
    dq_push_end = rx_wptr + {{(RX_AW-1){1'b0}}, rx_we & (rx_bcnt[1:0] != 2'd0)};
    dq_push_len = rx_bcnt - 11'd4;
    if (rx_stb & (rx_st == RX_DATA) & rx_dpos[0] & ~crs_s & ~rx_crs_ev)
      dq_push = (promisc | rx_ucast | rx_bcast | (rx_mcast & allmulti)) &
                ~rx_ovf & ~rx_long & ~rx_ersn & ~er_now &
                (rx_bcnt >= MIN_LEN) & (rx_crc == CRC_RES) &
                (dq_cnt < NDESC) &
                ((rx_bcnt[1:0] == 2'd0) | rx_room);
  end

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rx_st     <= RX_IDLE;
      rx_dpos   <= 2'd0;
      rx_crs_ev <= 1'b0;
      rx_sh     <= 6'h0;
      rx_word   <= 24'h0;
      rx_bcnt   <= 11'd0;
      rx_crc    <= 32'hFFFF_FFFF;
      rx_ucast  <= 1'b0;
      rx_bcast  <= 1'b0;
      rx_mcast  <= 1'b0;
      rx_ersn   <= 1'b0;
      rx_ovf    <= 1'b0;
      rx_long   <= 1'b0;
      rx_wptr   <= '0;
      rx_commit <= '0;
      rx_done   <= 1'b0;
      cnt_crc   <= 8'h0;
      cnt_ovf   <= 8'h0;
      cnt_len   <= 8'h0;
      cnt_rxer  <= 8'h0;
    end
    else
    begin
      rx_done <= 1'b0;
      if (we_rxerr)
      begin
        cnt_crc  <= 8'h0;
        cnt_ovf  <= 8'h0;
        cnt_len  <= 8'h0;
        cnt_rxer <= 8'h0;
      end

      if (rx_rst)
      begin
        rx_st     <= RX_IDLE;
        rx_wptr   <= '0;
        rx_commit <= '0;
      end
      else if (rx_stb)
      begin
        case (rx_st)
        RX_IDLE:
          if (crs_s & rx_on)
            rx_st <= RX_PRE;

        RX_PRE:                       // wait for the SFD's last dibit (11)
          if (~crs_s)
            rx_st <= RX_IDLE;
          else if (rxd_s == 2'b11)
          begin
            rx_st    <= RX_DATA;
            rx_dpos  <= 2'd0;
            rx_bcnt  <= 11'd0;
            rx_crc   <= 32'hFFFF_FFFF;
            rx_ucast <= 1'b1;
            rx_bcast <= 1'b1;
            rx_mcast <= 1'b0;
            rx_ersn  <= 1'b0;
            rx_ovf   <= 1'b0;
            rx_long  <= 1'b0;
            rx_wptr  <= rx_commit;
          end

        RX_DATA:
          if (~rx_dpos[0])            // first dibit of a nibble
          begin
            rx_crs_ev <= crs_s;
            rx_sh     <= {rxd_s, rx_sh[5:2]};
            rx_dpos   <= rx_dpos + 1'b1;
            rx_ersn   <= rx_ersn | er_now;
          end
          else if (~crs_s & ~rx_crs_ev) // end of frame
          begin
            rx_st <= RX_IDLE;
            if (dq_push)
            begin
              rx_commit <= dq_push_end;
              rx_done   <= 1'b1;
            end
            else if (promisc | rx_ucast | rx_bcast | (rx_mcast & allmulti))
            begin
              if (rx_ovf | (dq_cnt >= NDESC) |
                  ((rx_bcnt[1:0] != 2'd0) & ~rx_room))
                cnt_ovf  <= cnt_ovf  + {7'h0, (cnt_ovf  != 8'hFF)};
              else if (rx_ersn | er_now)
                cnt_rxer <= cnt_rxer + {7'h0, (cnt_rxer != 8'hFF)};
              else if (rx_long | (rx_bcnt < MIN_LEN))
                cnt_len  <= cnt_len  + {7'h0, (cnt_len  != 8'hFF)};
              else if (rx_crc != CRC_RES)
                cnt_crc  <= cnt_crc  + {7'h0, (cnt_crc  != 8'hFF)};
            end
          end
          else                        // second dibit of a nibble
          begin
            rx_ersn <= rx_ersn | er_now;
            if (rx_dpos != 2'd3)
            begin
              rx_sh   <= {rxd_s, rx_sh[5:2]};
              rx_dpos <= rx_dpos + 1'b1;
            end
            else                      // byte complete
            begin
              rx_dpos <= 2'd0;
              rx_crc  <= crc_byte(rx_crc, rx_byte);
              rx_bcnt <= rx_bcnt + 1'b1;
              if (rx_bcnt == MAX_LEN)
                rx_long <= 1'b1;
              if (rx_bcnt < 11'd6)    // destination address
              begin
                rx_ucast <= rx_ucast & (rx_byte == mac[8*rx_bcnt[2:0] +: 8]);
                rx_bcast <= rx_bcast & (rx_byte == 8'hFF);
                if (rx_bcnt == 11'd0)
                  rx_mcast <= rx_byte[0];
              end
              case (rx_bcnt[1:0])
              2'd0: rx_word[7:0]   <= rx_byte;
              2'd1: rx_word[15:8]  <= rx_byte;
              2'd2: rx_word[23:16] <= rx_byte;
              2'd3: ;
              endcase
              if (rx_we)
                rx_wptr <= rx_wptr + 1'b1;
              else if ((rx_bcnt[1:0] == 2'd3) & ~rx_ovf & ~rx_long)
                rx_ovf <= 1'b1;       // no room for the word
            end
          end

        default:
          rx_st <= RX_IDLE;
        endcase
      end
    end
  end

/*******************************************************************************
  ETH_RXDATA read-ahead: the word at rx_rptr is fetched into rx_pf_data
  whenever the pointer moves or the receiver writes that word, so a host
  read never returns a stale word.
*******************************************************************************/
  assign rx_pf_inval = rx_rst | dq_pop | re_rxdata |
                       (rx_we & (rx_waddr == rx_rptr));
  assign rx_pf_req   = ~rx_pf_vld & ~rx_pf_q;

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      rx_pf_data <= 32'h0;
      rx_pf_vld  <= 1'b0;
      rx_pf_q    <= 1'b0;
    end
    else if (rx_pf_inval)
    begin
      rx_pf_vld <= 1'b0;
      rx_pf_q   <= 1'b0;
    end
    else if (rx_pf_q)
    begin
      rx_pf_data <= ram_rdata;
      rx_pf_vld  <= 1'b1;
      rx_pf_q    <= 1'b0;
    end
    else
      rx_pf_q <= rx_pf_go;
  end

/*******************************************************************************
  Shared frame buffer arbiter: one access per clock
*******************************************************************************/
  always @ (*)
  begin
    ram_en      = 1'b0;
    ram_we      = 1'b0;
    ram_addr    = '0;
    ram_wdata   = rx_wdata;
    tx_hold_go  = 1'b0;
    tx_fetch_go = 1'b0;
    rx_pf_go    = 1'b0;
    if (rx_we)                        // receiver: cannot wait
    begin
      ram_en    = 1'b1;
      ram_we    = 1'b1;
      ram_addr  = {1'b1, rx_waddr};
      ram_wdata = rx_wdata;
    end
    else if (tx_fetch_req)            // transmitter's next word
    begin
      ram_en      = 1'b1;
      ram_addr    = {1'b0, tx_need};
      tx_fetch_go = 1'b1;
    end
    else if (tx_hold_v)               // host transmit word
    begin
      ram_en     = 1'b1;
      ram_we     = 1'b1;
      ram_addr   = {1'b0, tx_hold_addr};
      ram_wdata  = tx_hold_data;
      tx_hold_go = 1'b1;
    end
    else if (rx_pf_req)               // ETH_RXDATA read-ahead
    begin
      ram_en   = 1'b1;
      ram_addr = {1'b1, rx_rptr};
      rx_pf_go = 1'b1;
    end
  end

  ips_eth_spram #(.AW (BUF_AW)) ips_eth_buf (
   // inputs
        .clk              (clk),              // from top
        .en               (ram_en),           // from arbiter
        .we               (ram_we),           // from arbiter
        .addr             (ram_addr),         // from arbiter
        .wdata            (ram_wdata),        // from arbiter
   // outputs
        .rdata            (ram_rdata)         // to transmitter, read-ahead
        );

/*******************************************************************************
  Receive frame queue and host read pointer
*******************************************************************************/
  assign dq_pop = we_rxstat & (dq_cnt != 0);

  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      dq_wp   <= '0;
      dq_rp   <= '0;
      dq_cnt  <= '0;
      rx_base <= '0;
      rx_rptr <= '0;
    end
    else if (rx_rst)
    begin
      dq_wp   <= '0;
      dq_rp   <= '0;
      dq_cnt  <= '0;
      rx_base <= '0;
      rx_rptr <= '0;
    end
    else
    begin
      if (dq_push)
      begin
        dq_end[dq_wp] <= dq_push_end;
        dq_len[dq_wp] <= dq_push_len;
        dq_wp         <= dq_wp + 1'b1;
      end
      if (dq_pop)
      begin
        rx_base <= dq_end[dq_rp];
        rx_rptr <= dq_end[dq_rp];
        dq_rp   <= dq_rp + 1'b1;
      end
      else if (re_rxdata)
        rx_rptr <= rx_rptr + 1'b1;
      dq_cnt <= dq_cnt + {{DW{1'b0}}, dq_push} - {{DW{1'b0}}, dq_pop};
    end
  end

 endmodule

/*******************************************************************************
  Single-port RAM with a registered read: one access per clock, read data one
  clock later and held until the next read.
  BEHV (simulation, FPGA): behavioural, maps to block RAM on an FPGA.
  Otherwise: one RM_IHPSG13_1P_1024x32_c2_bm_bist macro, so AW must be 10
  (ips_eth BUF_AW = 10). BIST is tied off and all byte-mask bits are set.
*******************************************************************************/
 module ips_eth_spram #(
        parameter AW = 10             // Address width
        ) (
        input               clk,      // System clock
        input               en,       // Access enable
        input               we,       // Write enable
        input      [AW-1:0] addr,     // Address
        input        [31:0] wdata,    // Write data
        output logic [31:0] rdata     // Read data, one clock later
        );

`ifdef BEHV
  logic  [31:0] mem [0:(1<<AW)-1];    // Storage

  always @ (posedge clk)
  begin
    if (en)
    begin
      if (we)
        mem[addr] <= wdata;
      else
        rdata <= mem[addr];
    end
  end
`else
  RM_IHPSG13_1P_1024x32_c2_bm_bist ram_inst (
    .A_CLK            (clk),
    .A_MEN            (en),
    .A_WEN            (en & we),
    .A_REN            (en & ~we),
    .A_ADDR           (addr),
    .A_DIN            (wdata),
    .A_DLY            (1'b1),
    .A_DOUT           (rdata),
    .A_BM             (32'hffff_ffff),
    .A_BIST_CLK       (1'b0),
    .A_BIST_EN        (1'b0),
    .A_BIST_MEN       (1'b0),
    .A_BIST_WEN       (1'b0),
    .A_BIST_REN       (1'b0),
    .A_BIST_ADDR      ({AW{1'b0}}),
    .A_BIST_DIN       (32'h0),
    .A_BIST_BM        (32'h0)
    );
`endif

 endmodule
