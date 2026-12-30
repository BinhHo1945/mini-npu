// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : 64-lane vector datapath: operand row, working and product
//             registers, LN statistics and the shared rescale-and-saturate
//             output stage.
// Parameters: none.
// Ports     : clk       in  - clock.
//             state     in  - controller phase.
//             mult, mult_b, shift, gelu_b, gelu_k
//                       in  - sampled configuration fields.
//             mem_row   in  - [511:0] tensor memory read row.
//             first_chunk, first_tile in - first LINEAR chunk / key tile.
//             col       in  - LINEAR column group being accumulated.
//             dot       in  - PAR dot products.
//             upd, r, e, vmask, v_tile in - attention update and V rows.
//             bias, gamma in - parameters of the selected set.
//             rc        in  - [27:0] reciprocal from the divider.
//             radicand  out - [39:0] LN var * 256.
//             row_q     out - [511:0] held operand row (ADD: A, ATTN: Q).
//             wr_data   out - [511:0] destination row.
// Operation : row_q holds the first operand row while the memory port reads
//             something else. Every destination lane is
//             sat8(RNE(value, shift)), where value depends on the operation.
//             LINEAR: acc sums PAR columns per cycle, prod <= (acc + bias) * mult
//             (NUM-020, NUM-021).
//             LN: acc <= c, then z = RNE(c * rc, 19), prod <= z * gamma + bias
//             (NUM-050 to NUM-052).
//             ATTN: acc <= RNE(acc * r, 15) + sum of e * V per tile;
//             value = acc * rc with a fixed shift of 36.
//             ADD: value = A * mult + B * mult_b (NUM-040).
//             GELU: acc <= x * (k + sign(x) * p), then prod <= acc * mult
//             (NUM-060, NUM-061); value = prod (NUM-061).
//             Datapath registers have no reset (CON-004).
// =============================================================================
module vu_vec_unit
  import vu_pkg::*;
#(
  parameter int PAR = 8
) (
  input  logic             clk,
  input  state_e           state,
  input  logic             first_chunk,
  input  logic             first_tile,
  input  var logic [PAR-1:0][ROW_W-1:0] v_tile,
  input  logic             upd,
  input  logic [E_W-1:0]   r,
  input  var logic [PAR-1:0][E_W-1:0] e,
  input  logic [PAR-1:0]   vmask,
  output logic [ROW_W-1:0] row_q,
  input  logic [15:0]      mult,
  input  logic [15:0]      mult_b,
  input  logic [5:0]       shift,
  input  logic [9:0]       gelu_b,
  input  logic [19:0]      gelu_k,
  input  logic [ROW_W-1:0] mem_row,
  input  logic [5:0]       col,
  input  var logic [PAR-1:0][DOT_W-1:0] dot,
  input  var logic [D-1:0][31:0] bias,
  input  var logic [D-1:0][15:0] gamma,
  input  logic [RC_W-1:0]  rc,
  output logic [RAD_W-1:0] radicand,
  output logic [ROW_W-1:0] wr_data
);

  logic signed [C_W-1:0]   c      [D];  // LN deviations
  logic signed [ACC_W-1:0] acc_q  [D];  // working vector
  logic signed [PRD_W-1:0] prod_q [D];  // scaled vector before rounding

  // LN row statistics (NUM-050): sum, deviations c and variance var.
  always_comb begin
    logic signed [SUM_W-1:0] sum;
    logic [RAD_W-1:0]        var_sum;
    sum = '0;
    for (int d = 0; d < D; d++) sum += SUM_W'($signed(mem_row[d*ELEM_W +: ELEM_W]));
    var_sum = '0;
    for (int d = 0; d < D; d++) begin
      c[d] = (C_W'($signed(mem_row[d*ELEM_W +: ELEM_W])) <<< 6) - C_W'(sum);
      var_sum += RAD_W'($signed(c[d]) * $signed(c[d]));
    end
    radicand = var_sum << 8;
  end

  // Operand row register.
  always_ff @(posedge clk) begin
    if ((state == ST_ADD_B) || ((state == ST_ATT_P0) && first_tile)) row_q <= mem_row;
  end

  // Output stage: one value per lane, then shared rounding and saturation.
  for (genvar d = 0; d < D; d++) begin : g_out
    logic signed [ELEM_W-1:0] a, b, x;
    logic signed [VAL_W-1:0]  value;
    logic [ELEM_W:0]          x_abs;
    logic [9:0]               arg;
    logic [9:0]               diff;
    logic signed [ACC_W-1:0]  p, factor, poly;
    logic signed [BSUM_W-1:0] mul_in;
    logic signed [Z_W-1:0]    z;
    logic signed [ACC_W-1:0]  attn_next;

    assign a = row_q[d*ELEM_W +: ELEM_W];
    assign b = mem_row[d*ELEM_W +: ELEM_W];
    assign x = mem_row[d*ELEM_W +: ELEM_W];

    // acc = RNE(acc * r, 15) + sum of e * V; masked V rows never enter the
    // adder, so unknown data cannot reach the result (steps 7, NUM-072).
    always_comb begin
      logic signed [ACC_W-1:0] sum_ev;
      sum_ev = '0;
      for (int j = 0; j < PAR; j++) begin
        logic signed [ELEM_W-1:0] v;
        v = vmask[j] ? v_tile[j][d*ELEM_W +: ELEM_W] : '0;
        sum_ev += ACC_W'($signed({1'b0, e[j]})) * ACC_W'(v);
      end
      attn_next = ACC_W'(rne(VAL_W'(acc_q[d]) * VAL_W'($signed({1'b0, r})), SOFT_SH)) +
                  sum_ev;
    end

    // z = RNE(c * rc, 19), 10 fraction bits (NUM-052).
    assign z = Z_W'(rne(VAL_W'(acc_q[d]) * VAL_W'($signed({1'b0, rc})), LN_SH));
    // GELU polynomial; abs(-128) is 128, so abs needs one more bit.
    always_comb begin
      x_abs  = x[ELEM_W-1] ? (ELEM_W+1)'(-(ELEM_W+1)'(x)) : (ELEM_W+1)'(x);
      arg    = (10'(x_abs) < gelu_b) ? 10'(x_abs) : gelu_b;
      diff   = gelu_b - arg;
      p      = ACC_W'(gelu_k) - ACC_W'(diff) * ACC_W'(diff);
      factor = ACC_W'(gelu_k);
      if (x[ELEM_W-1])      factor = factor - p;
      else if (x != 8'sd0)  factor = factor + p;
      poly   = ACC_W'(x) * factor;
    end

    // LINEAR adds the bias before the shared multiplier (NUM-020, NUM-021).
    assign mul_in = (state == ST_LIN_MUL) ? BSUM_W'(acc_q[d]) + BSUM_W'($signed(bias[d]))
                                           : BSUM_W'(acc_q[d]);

    // Working and product registers of the lane.
    always_ff @(posedge clk) begin
      if ((state == ST_LIN_RD) && first_chunk) acc_q[d] <= '0;
      if ((state == ST_LIN_MAC) && (col == 6'(d / PAR))) begin
        acc_q[d] <= acc_q[d] + ACC_W'($signed(dot[d % PAR]));
      end
      if (state == ST_GELU_POLY) acc_q[d] <= poly;
      if (state == ST_ATT_Q) acc_q[d] <= '0;
      if (upd)               acc_q[d] <= attn_next;
      if (state == ST_LN_STAT) acc_q[d] <= ACC_W'(c[d]);
      if (state == ST_LN_Z)    acc_q[d] <= ACC_W'(z);
      if (state == ST_LN_AFF) begin
        prod_q[d] <= PRD_W'(acc_q[d]) * PRD_W'($signed(gamma[d])) + PRD_W'($signed(bias[d]));
      end
      if ((state == ST_GELU_MUL) || (state == ST_LIN_MUL)) begin
        prod_q[d] <= PRD_W'(mul_in) * PRD_W'($signed({1'b0, mult}));
      end
    end

    // Operation-specific value before rescaling; multipliers are unsigned.
    always_comb begin
      value = VAL_W'(prod_q[d]);
      if (state == ST_ATT_WR) value = VAL_W'(acc_q[d]) * VAL_W'($signed({1'b0, rc}));
      if (state == ST_ADD_WR) begin
        value = VAL_W'(a) * VAL_W'($signed({1'b0, mult})) +
                VAL_W'(b) * VAL_W'($signed({1'b0, mult_b}));
      end
    end

    assign wr_data[d*ELEM_W +: ELEM_W] = sat8(rne(value, (state == ST_ATT_WR) ? NORM_SH : shift));
  end

endmodule
