// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Sequential divider for the reciprocal quot = floor(2^36 / den),
//             used by ATTN (den = l) and LN (den = r).
// Parameters: none (widths from the package).
// Ports     : clk, rst_n in  - clock, asynchronous active-low reset.
//             start      in  - load den.
//             den        in  - [21:0] unsigned divisor.
//             last       out - the final iteration is in progress.
//             quot       out - [27:0] quotient, valid after the last cycle and
//                              held until the next start; 0 if den is 0.
// Operation : Restoring division, one quotient bit per cycle, 37 cycles. The
//             dividend 2^36 has a single one, fed in during the first cycle.
//             The quotient is below 2^28 for every legal divisor, so the leading
//             zero bits are shifted out of the register.
// =============================================================================
module vu_divider
  import vu_pkg::*;
(
  input  logic              clk,
  input  logic              rst_n,
  input  logic              start,
  input  logic [DEN_W-1:0]  den,
  output logic              last,
  output logic [RC_W-1:0]   quot
);

  logic             run_q;
  logic [5:0]       cnt_q;
  logic [DEN_W-1:0] den_q;
  logic [DEN_W-1:0] rem_q;
  logic [DEN_W:0]   shifted;
  logic             fits;

  assign last    = run_q && (cnt_q == 6'(DIVD_W - 1));
  assign shifted = {rem_q, (cnt_q == 6'd0)};
  assign fits    = (den_q != '0) && (shifted >= {1'b0, den_q});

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
      cnt_q <= cnt_q + 6'd1;
    end
  end

  // Data registers (no reset).
  always_ff @(posedge clk) begin
    if (start) begin
      den_q <= den;
      rem_q <= '0;
      quot  <= '0;
    end else if (run_q) begin
      rem_q <= fits ? DEN_W'(shifted - {1'b0, den_q}) : shifted[DEN_W-1:0];
      quot  <= {quot[RC_W-2:0], fits};
    end
  end

endmodule
