// =============================================================================
// Purpose   : Weight-stationary processing element.
// Parameters: SW - width of the partial sum.
// Ports     : clk      in  - clock.
//             wload    in  - store w_in in the shadow weight.
//             swap     in  - make the shadow weight active.
//             w_in     in  - signed [7:0].
//             a_in     in  - signed [7:0] activation from the left.
//             a_out    out - activation to the right, one cycle later.
//             s_in     in  - signed partial sum from above.
//             s_out    out - s_in + a_in * weight, one cycle later.
// Operation : Datapath only, no reset.
// =============================================================================
module sa_pe #(
  parameter int SW = 21
) (
  input  logic                 clk,
  input  logic                 wload,
  input  logic                 swap,
  input  logic signed [7:0]    w_in,
  input  logic signed [7:0]    a_in,
  output logic signed [7:0]    a_out,
  input  logic signed [SW-1:0] s_in,
  output logic signed [SW-1:0] s_out
);

  logic signed [7:0] shadow_q, w_q;

  // Shadow and active weight, activation and partial sum registers.
  always_ff @(posedge clk) begin
    if (wload) shadow_q <= w_in;
    if (swap)  w_q <= shadow_q;
    a_out <= a_in;
    s_out <= s_in + SW'(a_in) * SW'(w_q);
  end

endmodule
