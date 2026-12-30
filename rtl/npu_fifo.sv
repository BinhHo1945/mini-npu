// =============================================================================
// Purpose   : Command queue of 16 entries with flush.
// Ports     : clk, rst_n in  - clock, asynchronous active-low reset.
//             flush      in  - drop every entry, also one pushed now.
//             push, din  in  - append an entry (the caller checks for space).
//             pop        in  - remove the head (the caller checks not empty).
//             head       out - oldest entry, valid while level is not 0.
//             level      out - number of entries, 0 to 16.
// Operation : An entry pushed in one cycle is visible at the head from the
//             next cycle. Storage has no reset.
// =============================================================================
module npu_fifo
  import npu_pkg::*;
(
  input  logic             clk,
  input  logic             rst_n,
  input  logic             flush,
  input  logic             push,
  input  logic [CMD_W-1:0] din,
  input  logic             pop,
  output logic [CMD_W-1:0] head,
  output logic [LVL_W-1:0] level
);

  localparam int PTR_W = $clog2(QDEPTH);

  logic [CMD_W-1:0] mem [QDEPTH];
  logic [PTR_W-1:0] rd_q, wr_q;

  assign head = mem[rd_q];

  // Pointers and level.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_q  <= '0;
      wr_q  <= '0;
      level <= '0;
    end else if (flush) begin
      rd_q  <= '0;
      wr_q  <= '0;
      level <= '0;
    end else begin
      if (push) wr_q <= wr_q + PTR_W'(1);
      if (pop)  rd_q <= rd_q + PTR_W'(1);
      level <= level + LVL_W'(push) - LVL_W'(pop);
    end
  end

  // Entry storage.
  always_ff @(posedge clk) begin
    if (push) mem[wr_q] <= din;
  end

endmodule
