// =============================================================================
// Purpose   : Three-stage requantization of one row of ARR accumulators
//             (NUM-011, NUM-012).
// Parameters: ARR - lanes.
// Ports     : clk        in  - clock.
//             acc        in  - ARR signed 32-bit accumulators (stage 1).
//             bias       in  - ARR signed 32-bit biases (stage 1).
//             mult       in  - ARR unsigned 31-bit multipliers (stage 2).
//             shift      in  - ARR 6-bit shifts (stage 3).
//             out_zp, act_min, act_max in - signed [7:0].
//             y          out - ARR result bytes, three cycles after acc.
// Operation : Stage 1 adds the bias, stage 2 multiplies, stage 3 rounds
//             (ties to even), saturates, adds the zero point and clamps. mult
//             and shift must be held for the whole row block. No reset.
// =============================================================================
module sa_post #(
  parameter int ARR = 8
) (
  input  logic                    clk,
  input  var logic [ARR-1:0][31:0]    acc,
  input  var logic [ARR-1:0][31:0]    bias,
  input  var logic [ARR-1:0][30:0]    mult,
  input  var logic [ARR-1:0][5:0]     shift,
  input  logic signed [7:0]       out_zp,
  input  logic signed [7:0]       act_min,
  input  logic signed [7:0]       act_max,
  output logic [ARR-1:0][7:0]     y
);

  localparam int SUM_W = 33;   // accumulator plus bias
  localparam int PRD_W = 66;   // times the multiplier, no overflow (NUM-011)
  localparam int RES_W = 67;   // rounded value plus zero point

  // RNE(v, n): v / 2^n to nearest, ties to even, for either sign.
  function automatic logic signed [PRD_W-1:0] rne(input logic signed [PRD_W-1:0] v,
                                                  input logic [5:0] sh);
    logic signed [PRD_W-1:0] q;
    logic guard, sticky;
    q      = v >>> sh;
    guard  = 1'b0;
    sticky = 1'b0;
    if (sh != 6'd0) begin
      guard  = v[7'(sh - 6'd1)];
      sticky = |(v & ~({PRD_W{1'b1}} << (sh - 6'd1)));
    end
    rne = q + $signed(PRD_W'(guard && (sticky || q[0])));
  endfunction

  for (genvar c = 0; c < ARR; c++) begin : g_lane
    logic signed [SUM_W-1:0] sum_q;
    logic signed [PRD_W-1:0] prod_q;
    logic signed [RES_W-1:0] shifted;
    logic signed [7:0]       sat, lo, res;

    // Stage 3: round, add the zero point, saturate, then clamp max first.
    always_comb begin
      shifted = RES_W'(rne(prod_q, shift[c])) + RES_W'(out_zp);
      if (shifted > RES_W'(127))       sat = 8'sd127;
      else if (shifted < -RES_W'(128)) sat = -8'sd128;
      else                             sat = shifted[7:0];
      lo  = (sat > act_min) ? sat : act_min;
      res = (lo < act_max) ? lo : act_max;
    end

    // Pipeline registers.
    always_ff @(posedge clk) begin
      sum_q  <= SUM_W'($signed(acc[c])) + SUM_W'($signed(bias[c]));
      prod_q <= PRD_W'(sum_q) * PRD_W'($signed({1'b0, mult[c]}));
      y[c]   <= res;
    end
  end

endmodule
