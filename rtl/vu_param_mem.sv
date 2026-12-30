// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : Parameter memory: gamma and bias, 16 sets x 64 lanes.
// Parameters: none.
// Ports     : clk      in  - clock.
//             wr_en    in  - write gamma and bias of one entry together.
//             wr_addr  in  - [9:0] {pset, n}.
//             wr_gamma in  - signed [15:0].
//             wr_bias  in  - signed [31:0].
//             rd_set   in  - [3:0] parameter set.
//             rd_gamma out - [63:0][15:0] all gammas of the set.
//             rd_bias  out - [63:0][31:0] all biases of the set.
// Operation : Synchronous write, combinational read of a whole set, because
//             LN and LINEAR use all 64 lanes in one cycle.
// =============================================================================
module vu_param_mem
  import vu_pkg::*;
(
  input  logic                clk,
  input  logic                wr_en,
  input  logic [ADDR_W-1:0]   wr_addr,
  input  logic signed [15:0]  wr_gamma,
  input  logic signed [31:0]  wr_bias,
  input  logic [3:0]          rd_set,
  output logic [D-1:0][15:0]  rd_gamma,
  output logic [D-1:0][31:0]  rd_bias
);

  // One small memory per lane.
  for (genvar n = 0; n < D; n++) begin : g_lane
    logic [15:0] gamma_mem [SLOTS];
    logic [31:0] bias_mem  [SLOTS];

    // Entry write; no reset on memory contents.
    always_ff @(posedge clk) begin
      if (wr_en && (wr_addr[5:0] == 6'(n))) begin
        gamma_mem[wr_addr[9:6]] <= wr_gamma;
        bias_mem[wr_addr[9:6]]  <= wr_bias;
      end
    end

    assign rd_gamma[n] = gamma_mem[rd_set];
    assign rd_bias[n]  = bias_mem[rd_set];
  end

endmodule
