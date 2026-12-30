// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Shared sizes, types and arithmetic helpers of the INT8
//             transformer block engine.
// Parameters: none (PAR is a parameter of the modules, default 8).
// Ports     : none.
// Operation : Defines the fixed dimensions of the specification, the operation
//             codes and controller states, and the arithmetic helpers that all
//             units share (ties-to-even rounding and saturation).
// =============================================================================
package vu_pkg;

  // Fixed dimensions (spec 5).
  localparam int D        = 64;               // vector length (lanes)
  localparam int ELEM_W   = 8;                // element width
  localparam int ROW_W    = D * ELEM_W;       // one tensor or weight word
  localparam int ADDR_W   = 10;               // {slot[3:0], row[5:0]}
  localparam int SLOTS    = 16;
  localparam int ACC_W    = 33;               // accumulator (exact results, NUM-002)
  localparam int PRD_W    = 50;               // accumulator times cfg_mult
  localparam int DOT_W    = 22;               // one dot product
  localparam int BSUM_W   = 34;               // accumulator plus bias
  localparam int RAD_W    = 40;               // LN var * 256
  localparam int ROOT_W   = 20;               // LN r
  localparam int DEN_W    = 22;               // divisor: l or r
  localparam int DIVD_W   = 37;               // bits of the dividend 2^36
  localparam int RC_W     = 28;               // quotient: l >= 2^15, r >= 1015
  localparam int SUM_W    = 15;               // LN row sum
  localparam int C_W      = 16;               // LN deviation
  localparam int Z_W      = 16;               // LN z, 10 fraction bits
  localparam logic [5:0] LN_SH = 6'd19;       // LN z scaling
  localparam int X_W      = 16;               // x, m of the softmax
  localparam int E_W      = 16;               // E(u) <= 2^15
  localparam int L_W      = 22;               // running sum l
  localparam logic [5:0] SOFT_SH = 6'd15;     // rescaling by r
  localparam logic [5:0] NORM_SH = 6'd36;     // normalization by 1/l
  localparam int KB_W     = 2;                // LINEAR chunk index

  // Operation codes of the engine.
  typedef enum logic [2:0] {
    OP_LINEAR = 3'd0,
    OP_ATTN = 3'd1,
    OP_ADD  = 3'd2,
    OP_LN   = 3'd3,
    OP_GELU = 3'd4
  } op_e;

  // Configuration sampled at an accepted start.
  typedef struct packed {
    logic [2:0]  op;
    logic [6:0]  s;
    logic        causal;
    logic [3:0]  src_a;
    logic [3:0]  src_b;
    logic [3:0]  src_c;
    logic [3:0]  dst;
    logic [3:0]  wsel;
    logic [2:0]  kb;
    logic [3:0]  psel;
    logic [15:0] mult;
    logic [15:0] mult_b;
    logic [5:0]  shift;
    logic [9:0]  gelu_b;
    logic [19:0] gelu_k;
  } cfg_t;

  // Controller states: IDLE plus the per-row phases of each operation.
  typedef enum logic [4:0] {
    ST_IDLE,
    ST_ADD_A,       // read row of A
    ST_ADD_B,       // hold A, read row of B
    ST_ADD_WR,      // add, rescale, write
    ST_GELU_RD,     // read row
    ST_GELU_POLY,   // polynomial
    ST_GELU_MUL,    // multiply by cfg_mult
    ST_GELU_WR,     // rescale, write
    ST_LIN_RD,     // read row chunk and first columns
    ST_LIN_MAC,    // multiply-accumulate PAR columns
    ST_LIN_MUL,    // add bias, multiply
    ST_LIN_WR,     // rescale, write
    ST_LN_RD,       // read row
    ST_LN_STAT,     // sum, deviations, variance; start square root
    ST_LN_SQRT,     // square root; start divider
    ST_LN_DIV,      // divide
    ST_LN_Z,        // multiply by reciprocal
    ST_LN_AFF,      // gamma and bias
    ST_LN_WR,       // rescale, write
    ST_ATT_Q,       // read query row, clear m, l, acc
    ST_ATT_P0,      // read key tile; update for the previous tile
    ST_ATT_P1,      // scores; read value tile
    ST_ATT_P2,      // scale and maximum
    ST_ATT_P3,      // exp2
    ST_ATT_DIV,     // last update and divide
    ST_ATT_WR       // normalize, write row and status
  } state_e;

  // Width of the common intermediate value of rounding and saturation.
  localparam int VAL_W = 64;

  // RNE(v, n): v / 2^n rounded to nearest, ties to even, for any sign (spec 1.4).
  function automatic logic signed [VAL_W-1:0] rne(input logic signed [VAL_W-1:0] v,
                                                  input logic [5:0] sh);
    logic signed [VAL_W-1:0] q;
    logic guard, sticky;
    q      = v >>> sh;
    guard  = 1'b0;
    sticky = 1'b0;
    if (sh != 6'd0) begin
      guard  = v[sh - 6'd1];
      sticky = |(v & ~({VAL_W{1'b1}} << (sh - 6'd1)));
    end
    rne = q + VAL_W'(guard && (sticky || q[0]));
  endfunction

  // Saturation to INT16.
  function automatic logic signed [X_W-1:0] sat16(input logic signed [VAL_W-1:0] v);
    if (v > signed'(VAL_W'(32767)))        sat16 = 16'sh7fff;
    else if (v < -signed'(VAL_W'(32768)))  sat16 = 16'sh8000;
    else                                  sat16 = v[X_W-1:0];
  endfunction

  // exp2 table: round(2^15 * 2^(-fp/32)), values of spec 7.3 (NUM-037).
  localparam logic [15:0] EXP2_LUT [32] = '{
    16'd32768, 16'd32066, 16'd31379, 16'd30706, 16'd30048, 16'd29405, 16'd28774, 16'd28158,
    16'd27554, 16'd26964, 16'd26386, 16'd25821, 16'd25268, 16'd24726, 16'd24196, 16'd23678,
    16'd23170, 16'd22674, 16'd22188, 16'd21713, 16'd21247, 16'd20792, 16'd20347, 16'd19911,
    16'd19484, 16'd19066, 16'd18658, 16'd18258, 16'd17867, 16'd17484, 16'd17109, 16'd16743
  };

  // E(u), about 2^15 * 2^(-u/32), for a non-negative difference u (NUM-036).
  function automatic logic [E_W-1:0] exp2_neg(input logic [X_W-1:0] u);
    logic [X_W-6:0] ip;
    ip = u[X_W-1:5];
    if (ip >= 11'd17) exp2_neg = '0;
    else exp2_neg = E_W'(rne(signed'(VAL_W'(EXP2_LUT[u[4:0]])), 6'(ip)));
  endfunction

  // Saturation to INT8.
  function automatic logic [ELEM_W-1:0] sat8(input logic signed [VAL_W-1:0] v);
    if (v > signed'(VAL_W'(127)))        sat8 = 8'h7f;
    else if (v < -signed'(VAL_W'(128)))  sat8 = 8'h80;
    else                                 sat8 = v[ELEM_W-1:0];
  endfunction

endpackage
