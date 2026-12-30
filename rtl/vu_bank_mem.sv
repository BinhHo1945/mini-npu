// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Banked 1024 x 512-bit memory, used as tensor memory ({slot, row})
//             and as weight memory ({wslot, n}).
// Parameters: PAR     - number of banks = rows returned by one tile read.
// Ports     : clk       in  - clock.
//             wr_en, wr_addr [9:0], wr_data [511:0] in - engine row write.
//             rd_en, rd_addr [9:0] in - engine read request.
//             rd_row    out - row at rd_addr, one cycle after rd_en.
//             rd_tile   out - PAR rows of the aligned group holding rd_addr.
//             dma_we, dma_waddr [12:0], dma_wdata [63:0] in - DMA word write.
//             dma_re, dma_raddr [12:0] in, dma_rdata out   - DMA word read.
// Operation : Row i is stored in bank i % PAR, so one read returns PAR
//             consecutive keys or columns. The engine has the write port; a DMA
//             write in the same cycle must be held back by the caller. The DMA
//             has its own read port and registers, so it cannot disturb the
//             engine (QUE-008). Word address = row * 8 + word. Read data is
//             held until the next read of the same port.
// =============================================================================
module vu_bank_mem
  import vu_pkg::*;
#(
  parameter int PAR = 8
) (
  input  logic                      clk,
  input  logic                      wr_en,
  input  logic [ADDR_W-1:0]         wr_addr,
  input  logic [ROW_W-1:0]          wr_data,
  input  logic                      rd_en,
  input  logic [ADDR_W-1:0]         rd_addr,
  output logic [ROW_W-1:0]          rd_row,
  output logic [PAR-1:0][ROW_W-1:0] rd_tile,
  input  logic                      dma_we,
  input  logic [ADDR_W+2:0]         dma_waddr,
  input  logic [63:0]               dma_wdata,
  input  logic                      dma_re,
  input  logic [ADDR_W+2:0]         dma_raddr,
  output logic [63:0]               dma_rdata
);

  localparam int BANK_W = $clog2(PAR);
  localparam int WORDS  = (1 << ADDR_W) / PAR;

  logic [BANK_W-1:0]      rd_bank_q, dma_bank_q;
  logic [ADDR_W-1:0]      w_row, dma_wrow, dma_rrow;
  logic [ROW_W-1:0]       w_data;
  logic [7:0]             w_be;
  logic [PAR-1:0][63:0]   dma_q;

  // Write port: the engine row, else one DMA word.
  assign dma_wrow = dma_waddr[ADDR_W+2:3];
  assign dma_rrow = dma_raddr[ADDR_W+2:3];
  assign w_row    = wr_en ? wr_addr : dma_wrow;
  assign w_data   = wr_en ? wr_data : {8{dma_wdata}};
  assign w_be     = wr_en ? 8'hFF : dma_we ? (8'd1 << dma_waddr[2:0]) : 8'd0;

  // One RAM per bank with a write enable per 64-bit word.
  for (genvar b = 0; b < PAR; b++) begin : g_bank
    logic [ROW_W-1:0] mem [WORDS];

    // RAM ports, read-first; no reset on memory contents.
    always_ff @(posedge clk) begin
      if (w_row[BANK_W-1:0] == BANK_W'(b)) begin
        for (int l = 0; l < 8; l++) begin
          if (w_be[l]) mem[w_row[ADDR_W-1:BANK_W]][64*l +: 64] <= w_data[64*l +: 64];
        end
      end
      if (rd_en)  rd_tile[b] <= mem[rd_addr[ADDR_W-1:BANK_W]];
      if (dma_re) dma_q[b]   <= mem[dma_rrow[ADDR_W-1:BANK_W]][64*dma_raddr[2:0] +: 64];
    end
  end

  // Remember which bank holds the requested row.
  always_ff @(posedge clk) begin
    if (rd_en)  rd_bank_q  <= rd_addr[BANK_W-1:0];
    if (dma_re) dma_bank_q <= dma_rrow[BANK_W-1:0];
  end

  assign rd_row    = rd_tile[rd_bank_q];
  assign dma_rdata = dma_q[dma_bank_q];

endmodule
