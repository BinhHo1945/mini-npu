// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Sequential integer square root, root = floor(sqrt(radicand)).
// Parameters: none (widths from the package).
// Ports     : clk, rst_n in  - clock, asynchronous active-low reset.
//             start      in  - load radicand.
//             radicand   in  - [39:0] unsigned.
//             last       out - the final iteration is in progress.
//             root_next  out - [19:0] result, valid while last is 1.
// Operation : Restoring digit recurrence, two radicand bits per cycle, 20
//             cycles after start. The result is offered combinationally in the
//             last cycle so that the next unit can load it at the same edge.
// =============================================================================
module vu_isqrt
  import vu_pkg::*;
(
  input  logic              clk,
  input  logic              rst_n,
  input  logic              start,
  input  logic [RAD_W-1:0]  radicand,
  output logic              last,
  output logic [ROOT_W-1:0] root_next
);

  logic              run_q;
  logic [4:0]        cnt_q;
  logic [RAD_W-1:0]  rad_q;   // remaining radicand bits, consumed from the top
  logic [ROOT_W-1:0] rem_q;   // below 2^20 before every step
  logic [ROOT_W-1:0] root_q;
  logic [ROOT_W+1:0] shifted, trial;
  logic [ROOT_W-1:0] rem_next;

  assign last = run_q && (cnt_q == 5'(ROOT_W - 1));

  // One recurrence step: try to set the next root bit.
  always_comb begin
    shifted   = {rem_q, rad_q[RAD_W-1 -: 2]};
    trial     = {root_q, 2'b01};
    rem_next  = ROOT_W'(shifted);
    root_next = {root_q[ROOT_W-2:0], 1'b0};
    if (shifted >= trial) begin
      rem_next     = ROOT_W'(shifted - trial);
      root_next[0] = 1'b1;
    end
  end

  // Iteration control (reset).
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      run_q <= 1'b0;
      cnt_q <= '0;
    end else if (start) begin
      run_q <= 1'b1;
      cnt_q <= '0;
    end else if (run_q) begin
      run_q <= !last;
      cnt_q <= cnt_q + 5'd1;
    end
  end

  // Data registers (no reset).
  always_ff @(posedge clk) begin
    if (start) begin
      rad_q  <= radicand;
      rem_q  <= '0;
      root_q <= '0;
    end else if (run_q) begin
      rad_q  <= rad_q << 2;
      rem_q  <= rem_next;
      root_q <= root_next;
    end
  end

endmodule
