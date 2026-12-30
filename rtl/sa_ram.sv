// =============================================================================
// Purpose   : Systolic array record memory, built from NB banks of 64 bits so
//             that one record can be read or written at once while the DMA
//             uses 64-bit words. Used for SA_A, SA_W and SA_Y.
// Parameters: NB      - 64-bit words per record (1 or 2).
//             RECORDS - number of records.
// Ports     : clk        in  - clock.
//             wwe, waddr, wdata   in  - write one 64-bit word (DMA).
//             rwe, rwaddr, rwdata in  - write one record (array).
//             re, raddr  in  - read one record; rdata follows one cycle later.
//             rdata      out - [NB*64-1:0] record, held until the next read.
// Operation : Word address = record * NB + word. The two write ports are never
//             used on the same memory. No reset on contents.
// =============================================================================
module sa_ram #(
  parameter int NB      = 1,
  parameter int RECORDS = 512,
  localparam int RA_W   = $clog2(RECORDS),
  localparam int WA_W   = $clog2(RECORDS * NB)
) (
  input  logic              clk,
  input  logic              wwe,
  input  logic [WA_W-1:0]   waddr,
  input  logic [63:0]       wdata,
  input  logic              rwe,
  input  logic [RA_W-1:0]   rwaddr,
  input  logic [NB*64-1:0]  rwdata,
  input  logic              re,
  input  logic [RA_W-1:0]   raddr,
  output logic [NB*64-1:0]  rdata
);

  // One simple dual-port RAM per 64-bit bank.
  for (genvar b = 0; b < NB; b++) begin : g_bank
    logic [63:0]     mem [RECORDS];
    logic            hit;
    logic [RA_W-1:0] word_rec;

    assign word_rec = RA_W'(waddr / WA_W'(NB));
    assign hit      = wwe && ((int'(waddr) % NB) == b);

    // RAM ports.
    always_ff @(posedge clk) begin
      if (rwe)      mem[rwaddr]   <= rwdata[64*b +: 64];
      else if (hit) mem[word_rec] <= wdata;
      if (re)       rdata[64*b +: 64] <= mem[raddr];
    end
  end

endmodule
