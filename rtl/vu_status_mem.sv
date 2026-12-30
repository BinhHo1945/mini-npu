// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : VU_ST: (m, l) of each row of the last ATTN commands (MEM-005,
//             MEM-006).
// Parameters: none.
// Ports     : clk     in  - clock.
//             wr_en, wr_row [5:0], wr_m [15:0], wr_l [21:0] in - engine write.
//             rd_en, rd_row [5:0] in - DMA read request.
//             rd_data [63:0] out - record one cycle later: bytes 0-1 m,
//                                  bytes 4-7 l, other bits 0.
// Operation : One write port and one registered read port.
// =============================================================================
module vu_status_mem
  import vu_pkg::*;
(
  input  logic                  clk,
  input  logic                  wr_en,
  input  logic [5:0]            wr_row,
  input  logic signed [X_W-1:0] wr_m,
  input  logic [L_W-1:0]        wr_l,
  input  logic                  rd_en,
  input  logic [5:0]            rd_row,
  output logic [63:0]           rd_data
);

  logic [X_W+L_W-1:0] mem [D];
  logic [X_W+L_W-1:0] rd_q;

  // RAM port registers; no reset on memory contents.
  always_ff @(posedge clk) begin
    if (wr_en) mem[wr_row] <= {wr_m, wr_l};
    if (rd_en) rd_q <= mem[rd_row];
  end

  // Record layout.
  assign rd_data = {32'(rd_q[L_W-1:0]), 16'd0, rd_q[L_W +: X_W]};

endmodule
