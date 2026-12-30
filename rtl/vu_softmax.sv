// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Online softmax state of the tiled attention: score scaling,
//             running maximum m, running sum l and the exp2 factors.
// Parameters: PAR      - keys per tile, 8 or 16.
// Ports     : clk      in  - clock.
//             rst_n    in  - asynchronous active-low reset (upd only).
//             state    in  - controller phase.
//             mult     in  - sampled cfg_mult.
//             shift    in  - sampled cfg_shift.
//             kmask    in  - [PAR-1:0] valid keys of the tile in progress.
//             score    in  - PAR x signed [21:0] scores, valid in ST_ATT_P1.
//             upd      out - apply the update of the previous tile this cycle.
//             r        out - [15:0] rescale factor E(m_new - m).
//             e        out - PAR x [15:0] key weights, 0 for masked keys.
//             vmask    out - [PAR-1:0] valid keys of the tile being applied.
//             m        out - running maximum.
//             l_next   out - [21:0] sum including the update in progress.
// Operation : Four cycles per tile: P1 registers the scores, P2 registers x and
//             m_new, P3 registers r and e, and the following cycle (upd)
//             commits l, m and the accumulators (steps 1 to 8 of spec 7.3).
//             ST_ATT_Q starts a row with m = -32768 and l = 0.
// =============================================================================
module vu_softmax
  import vu_pkg::*;
#(
  parameter int PAR = 8
) (
  input  logic                      clk,
  input  logic                      rst_n,
  input  state_e                    state,
  input  logic [15:0]               mult,
  input  logic [5:0]                shift,
  input  logic [PAR-1:0]            kmask,
  input  var logic [PAR-1:0][DOT_W-1:0] score,
  output logic                      upd,
  output logic [E_W-1:0]            r,
  output logic [PAR-1:0][E_W-1:0]   e,
  output logic [PAR-1:0]            vmask,
  output logic signed [X_W-1:0]     m,
  output logic [L_W-1:0]            l_next
);

  localparam logic signed [X_W-1:0] M_INIT = {1'b1, {(X_W-1){1'b0}}};

  logic [PAR-1:0][DOT_W-1:0] score_q;
  logic signed [X_W-1:0]     x_d [PAR];
  logic signed [X_W-1:0]     x_q [PAR];
  logic signed [X_W-1:0]     m_new_d, m_new_q;
  logic [E_W-1:0]            r_d;
  logic [E_W-1:0]            e_d [PAR];
  logic [L_W-1:0]            l_q;

  // Scale each score and take the maximum over the valid keys only.
  always_comb begin
    m_new_d = m;
    for (int j = 0; j < PAR; j++) begin
      x_d[j] = sat16(rne(VAL_W'($signed(score_q[j])) *
                         VAL_W'($signed({1'b0, mult})), shift));
      if (kmask[j] && (x_d[j] > m_new_d)) m_new_d = x_d[j];
    end
  end

  // exp2 factors; the differences are never negative.
  always_comb begin
    r_d = exp2_neg(X_W'(m_new_q - m));
    for (int j = 0; j < PAR; j++) begin
      e_d[j] = kmask[j] ? exp2_neg(X_W'(m_new_q - x_q[j])) : '0;
    end
  end

  // l = RNE(l * r, 15) + sum of e (step 6).
  always_comb begin
    logic [L_W-1:0] acc_e;
    acc_e = '0;
    for (int j = 0; j < PAR; j++) acc_e += L_W'(e[j]);
    l_next = l_q;
    if (upd) begin
      l_next = L_W'(rne(signed'(VAL_W'(l_q)) * signed'(VAL_W'(r)), SOFT_SH)) + acc_e;
    end
  end

  // Valid bit of the pending update: control state, so it is reset.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) upd <= 1'b0;
    else        upd <= (state == ST_ATT_P3);
  end

  // Stage and row state registers (datapath, no reset).
  always_ff @(posedge clk) begin
    if (state == ST_ATT_P1) score_q <= score;
    if (state == ST_ATT_P2) begin
      for (int j = 0; j < PAR; j++) x_q[j] <= x_d[j];
      m_new_q <= m_new_d;
    end
    if (state == ST_ATT_P3) begin
      r <= r_d;
      for (int j = 0; j < PAR; j++) e[j] <= e_d[j];
      vmask <= kmask;
    end
    if (state == ST_ATT_Q) begin
      m   <= M_INIT;
      l_q <= '0;
    end else if (upd) begin
      m   <= m_new_q;
      l_q <= l_next;
    end
  end

endmodule
