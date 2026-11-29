 module ips_fifo #(
        parameter WIDTH = 32,         // Data width
        parameter DEPTH = 8,          // Number of entries (power of 2)
        parameter AW    = 3           // Address width, log2(DEPTH)
        ) (
   // input
        clk,                          // from top
        rst_n,                        // from top

        flush,                        // from ips_regs
        push,                         // from writer
        wdata,                        // from writer
        pop,                          // from reader

   // output
        rdata,                        // to reader
        full,                         // to writer
        empty                         // to reader
        );

/*******************************************************************************
  inputs
*******************************************************************************/
  input              clk;             // System clock
  input              rst_n;           // System reset

  input              flush;           // Empty the FIFO
  input              push;            // Write wdata into the FIFO
  input  [WIDTH-1:0] wdata;           // Write data
  input              pop;             // Remove the head entry

/*******************************************************************************
  outputs
*******************************************************************************/
  output [WIDTH-1:0] rdata;           // Head entry (first word fall through)
  output             full;            // FIFO full, push is ignored
  output             empty;           // FIFO empty, pop is ignored

/*******************************************************************************
  wires
*******************************************************************************/
  logic  [WIDTH-1:0] mem [0:DEPTH-1]; // FIFO storage
  logic     [AW-1:0] wr_ptr;          // Write pointer
  logic     [AW-1:0] rd_ptr;          // Read pointer
  logic       [AW:0] count;           // Number of entries
  logic              wr;              // Push accepted
  logic              rd;              // Pop accepted

/*******************************************************************************
  IPS FIFO
*******************************************************************************/
  // A push when full or a pop when empty is dropped, like the 16550 FIFOs
  assign wr    = push & ~full;
  assign rd    = pop & ~empty;
  assign full  = (count == DEPTH[AW:0]);
  assign empty = (count == {(AW+1){1'b0}});
  assign rdata = mem[rd_ptr];

  // Storage
  always @ (posedge clk)
  begin
    if (wr)
      mem[wr_ptr] <= wdata;
  end

  // Pointers and entry count
  always @ (posedge clk or negedge rst_n)
  begin
    if (~rst_n)
    begin
      wr_ptr <= {AW{1'b0}};
      rd_ptr <= {AW{1'b0}};
      count  <= {(AW+1){1'b0}};
    end
    else if (flush)
    begin
      wr_ptr <= {AW{1'b0}};
      rd_ptr <= {AW{1'b0}};
      count  <= {(AW+1){1'b0}};
    end
    else
    begin
      if (wr)
        wr_ptr <= wr_ptr + 1'b1;
      if (rd)
        rd_ptr <= rd_ptr + 1'b1;
      case ({wr,rd})
        2'b10:   count <= count + 1'b1;
        2'b01:   count <= count - 1'b1;
        default: count <= count;
      endcase
    end
  end

 endmodule
