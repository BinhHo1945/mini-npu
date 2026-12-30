// =============================================================================
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Purpose   : PAR dot-product units of D signed INT8 multipliers each, shared
//             by LINEAR and by the attention score step.
// Parameters: PAR   - number of units, 8 or 16.
// Ports     : a     in  - [511:0] common operand (tensor row or query row).
//             b     in  - PAR x [511:0] second operands (weight columns or keys).
//             dot   out - PAR x signed [21:0] sums of products.
// Operation : Combinational. dot[p] = sum of a[k] * b[p][k]; |dot| <= 2^20.
// =============================================================================
module vu_dot_array
  import vu_pkg::*;
#(
  parameter int PAR = 8
) (
  input  logic [ROW_W-1:0]            a,
  input  var logic [PAR-1:0][ROW_W-1:0]   b,
  output logic [PAR-1:0][DOT_W-1:0]   dot
);

  // One adder tree per unit.
  for (genvar p = 0; p < PAR; p++) begin : g_unit
    always_comb begin
      logic signed [DOT_W-1:0] sum;
      sum = '0;
      for (int k = 0; k < D; k++) begin
        sum += DOT_W'($signed(a[k*ELEM_W +: ELEM_W])) *
               DOT_W'($signed(b[p][k*ELEM_W +: ELEM_W]));
      end
      dot[p] = sum;
    end
  end

endmodule
