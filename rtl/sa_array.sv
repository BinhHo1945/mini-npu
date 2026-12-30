// =============================================================================
// Purpose   : ARR x ARR systolic array with input skew and output deskew.
// Parameters: ARR - dimension. SW - partial sum width.
// Ports     : clk        in  - clock.
//             wload_row  in  - [ARR-1:0] rows that take w_data as shadow weight.
//             w_data     in  - ARR signed bytes, one weight row.
//             swap       in  - shadow to active in every element.
//             a_data     in  - ARR signed bytes, one activation row.
//             sum        out - ARR partial sums of one activation row, aligned.
// Operation : Activations flow right and partial sums flow down. Row r of the
//             input is delayed r cycles and column c of the output ARR-1-c
//             cycles, so the sums of the row presented in cycle n are all
//             valid in cycle n + 2*ARR - 1.
// =============================================================================
module sa_array #(
  parameter int ARR = 8,
  parameter int SW  = 21
) (
  input  logic                          clk,
  input  logic [ARR-1:0]                wload_row,
  input  var logic [ARR-1:0][7:0]           w_data,
  input  logic                          swap,
  input  var logic [ARR-1:0][7:0]           a_data,
  output logic [ARR-1:0][SW-1:0]        sum
);

  logic signed [7:0]    a_w [ARR][ARR+1];   // activation links, [row][column]
  logic signed [SW-1:0] s_w [ARR+1][ARR];   // sum links, [row][column]

  // Triangular skew of the inputs.
  for (genvar r = 0; r < ARR; r++) begin : g_skew
    if (r == 0) begin : g_direct
      assign a_w[0][0] = a_data[0];
    end else begin : g_delay
      logic [r-1:0][7:0] line_q;

      // Delay line of r stages.
      always_ff @(posedge clk) begin
        for (int i = 0; i < r; i++) line_q[i] <= (i == 0) ? a_data[r] : line_q[(i == 0) ? 0 : i-1];
      end

      assign a_w[r][0] = line_q[r-1];
    end
  end

  // Processing element grid.
  for (genvar r = 0; r < ARR; r++) begin : g_row
    for (genvar c = 0; c < ARR; c++) begin : g_col
      sa_pe #(.SW(SW)) u_pe (
        .clk, .wload(wload_row[r]), .swap, .w_in(w_data[c]),
        .a_in(a_w[r][c]), .a_out(a_w[r][c+1]),
        .s_in(s_w[r][c]), .s_out(s_w[r+1][c])
      );
    end
  end

  // Top of each column starts at zero; deskew at the bottom.
  for (genvar c = 0; c < ARR; c++) begin : g_deskew
    localparam int D = ARR - 1 - c;

    assign s_w[0][c] = '0;

    if (D == 0) begin : g_direct
      assign sum[c] = s_w[ARR][c];
    end else begin : g_delay
      logic [D-1:0][SW-1:0] line_q;

      // Delay line of D stages.
      always_ff @(posedge clk) begin
        for (int i = 0; i < D; i++) line_q[i] <= (i == 0) ? s_w[ARR][c] : line_q[(i == 0) ? 0 : i-1];
      end

      assign sum[c] = line_q[D-1];
    end
  end

endmodule
