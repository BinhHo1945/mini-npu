// =============================================================================
// Purpose   : Systolic array core: GEMM with bias, requantization and clamp
//             (spec 7.1), with its memories SA_A, SA_W, SA_P and SA_Y.
// Parameters: ARR - array dimension, 8 or 16.
// Ports     : clk, rst_n  in  - clock, asynchronous active-low reset.
//             start, cmd  in  - issue a GEMM.
//             done        out - completion cycle, T + 1 cycles after start.
//             mw_en, mw_code, mw_addr, mw_data in - DMA word write (SA_A/W/P).
//             mr_en, mr_addr in, mr_data out     - DMA word read of SA_Y.
// Operation : Loop order: row block mb of up to 16 rows, output tile nt, K tile
//             kt. LOAD_W takes ARR+1 cycles once. Each K tile takes SWAP (1)
//             and STREAM (R + 2*ARR): A rows enter the array, results are
//             accumulated and the next weight tile is read into the shadow
//             registers. After the last K tile, POST (R + 3) requantizes the
//             block and writes SA_Y. The total T equals spec 8.3.
// =============================================================================
module sa_core
  import npu_pkg::*;
#(
  parameter int ARR = 8
) (
  input  logic             clk,
  input  logic             rst_n,
  input  logic             start,
  input  logic [CMD_W-1:0] cmd,
  output logic             done,
  input  logic             mw_en,
  input  logic [2:0]       mw_code,
  input  logic [12:0]      mw_addr,
  input  logic [63:0]      mw_data,
  input  logic             mr_en,
  input  logic [12:0]      mr_addr,
  output logic [63:0]      mr_data
);

  localparam int NB       = ARR / 8;
  localparam int ARR_L    = $clog2(ARR);
  localparam int A_STRIDE = SA_K_MAX / ARR;              // records per A row
  localparam int W_STRIDE = SA_N_MAX / ARR;              // records per W row
  localparam int A_RECS   = SA_M_MAX * A_STRIDE;
  localparam int W_RECS   = SA_K_MAX * W_STRIDE;
  localparam int Y_RECS   = SA_M_MAX * W_STRIDE;
  localparam int SW       = 17 + ARR_L;                  // sum of ARR products
  localparam int CNT_W    = 7;

  sa_state_e state_q, state_d;

  // A command uses only some fields; the others have no effect (spec 6.1).
  // verilator lint_off UNUSEDSIGNAL
  logic [31:0]        c0, c1, c2, c3, c4;
  // verilator lint_on UNUSEDSIGNAL
  logic [6:0]         m_q, n_q;
  logic [9:0]         k_q;
  logic signed [7:0]  zp_q, amin_q, amax_q;
  logic [1:0]         mb_q;              // row block
  logic [3:0]         nt_q, wnt_q;       // output tile: in use, being loaded
  logic [6:0]         kt_q, wkt_q;       // K tile: in use, being loaded
  logic [CNT_W-1:0]   cnt_q;
  logic [6:0]         kt_num;
  logic [3:0]         nt_num;
  logic [2:0]         mb_num;
  logic [4:0]         rows;              // R of the current block
  logic               last_kt, last_nt, last_mb;
  logic               load_end, stream_end, post_end;

  logic               a_re, w_re, y_we;
  logic [NB*64-1:0]   a_rd, w_rd;
  logic [$clog2(A_RECS)-1:0] a_rec;
  logic [$clog2(W_RECS)-1:0] w_rec;
  logic [$clog2(Y_RECS)-1:0] y_rec;
  logic [9:0]         w_k;
  logic               wl_en_q;
  logic [ARR_L-1:0]   wl_row_q;
  logic [ARR-1:0]     wload_row;
  logic [ARR-1:0][7:0] a_data, w_data;
  logic [ARR-1:0]     w_col_ok;          // column tile*ARR+i is below N
  logic               w_row_ok;          // row k of the weight being stored is below K
  logic [ARR-1:0][SW-1:0] sum;
  logic [ARR-1:0][31:0] acc_q [SA_MB];
  logic [ARR-1:0][31:0] acc_row, bias_row;
  logic [ARR-1:0][30:0] mult_row;
  logic [ARR-1:0][5:0]  shift_row;
  logic [ARR-1:0][7:0]  y_row, y_data;
  logic [31:0]        bias_mem [SA_N_MAX];
  logic [30:0]        mult_mem [SA_N_MAX];
  logic [5:0]         shift_mem [SA_N_MAX];

  assign {c4, c3, c2, c1, c0} = cmd;

  // Loop bounds.
  assign kt_num  = 7'((11'(k_q) + 11'(ARR - 1)) >> ARR_L);
  assign nt_num  = 4'((8'(n_q) + 8'(ARR - 1)) >> ARR_L);
  assign mb_num  = 3'((8'(m_q) + 8'(SA_MB - 1)) >> 4);
  assign last_kt = (kt_q == kt_num - 7'd1);
  assign last_nt = (nt_q == nt_num - 4'd1);
  assign last_mb = (3'(mb_q) == mb_num - 3'd1);
  assign rows    = last_mb ? 5'(m_q - {1'b0, mb_q, 4'd0}) : 5'(SA_MB);

  // Last cycle of each timed state.
  assign load_end   = (cnt_q == CNT_W'(ARR));
  assign stream_end = (cnt_q == CNT_W'(rows) + CNT_W'(2 * ARR - 1));
  assign post_end   = (cnt_q == CNT_W'(rows) + CNT_W'(2));

  // Next state.
  always_comb begin
    state_d = state_q;
    case (state_q)
      SA_IDLE:   if (start)      state_d = SA_LOAD_W;
      SA_LOAD_W: if (load_end)   state_d = SA_SWAP;
      SA_SWAP:                   state_d = SA_STREAM;
      SA_STREAM: if (stream_end) state_d = last_kt ? SA_POST : SA_SWAP;
      SA_POST:   if (post_end)   state_d = (last_nt && last_mb) ? SA_IDLE : SA_SWAP;
      default:                   state_d = SA_IDLE;
    endcase
  end

  // State, cycle counter and completion pulse.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q <= SA_IDLE;
      cnt_q   <= '0;
      done    <= 1'b0;
      wl_en_q <= 1'b0;
    end else begin
      state_q <= state_d;
      cnt_q   <= ((state_d != state_q) || (state_q == SA_IDLE)) ? '0 : cnt_q + CNT_W'(1);
      done    <= (state_q == SA_POST) && post_end && last_nt && last_mb;
      wl_en_q <= w_re;
    end
  end

  // Command fields and loop indices.
  always_ff @(posedge clk) begin
    if ((state_q == SA_IDLE) && start) begin
      m_q    <= c1[6:0];
      k_q    <= c1[25:16];
      n_q    <= c2[6:0];
      zp_q   <= c2[23:16];
      amin_q <= c3[7:0];
      amax_q <= c3[15:8];
      mb_q   <= '0;
      nt_q   <= '0;
      kt_q   <= '0;
      wnt_q  <= '0;
      wkt_q  <= '0;
    end
    // The loader moves on to the following tile when a tile becomes active.
    if (state_q == SA_SWAP) begin
      if (wkt_q == kt_num - 7'd1) begin
        wkt_q <= '0;
        wnt_q <= (wnt_q == nt_num - 4'd1) ? 4'd0 : wnt_q + 4'd1;
      end else begin
        wkt_q <= wkt_q + 7'd1;
      end
    end
    if ((state_q == SA_STREAM) && stream_end) kt_q <= last_kt ? '0 : kt_q + 7'd1;
    if ((state_q == SA_POST) && post_end) begin
      nt_q <= last_nt ? '0 : nt_q + 4'd1;
      if (last_nt) mb_q <= mb_q + 2'd1;
    end
  end

  // Memory requests of the array.
  assign w_re  = ((state_q == SA_LOAD_W) || (state_q == SA_STREAM)) && (cnt_q < CNT_W'(ARR));
  assign w_k   = 10'((32'(wkt_q) << ARR_L) + 32'(cnt_q));
  assign w_rec = $clog2(W_RECS)'(32'(w_k) * W_STRIDE + 32'(wnt_q));
  assign a_re  = (state_q == SA_STREAM) && (cnt_q < CNT_W'(rows));
  assign a_rec = $clog2(A_RECS)'((32'({mb_q, 4'd0}) + 32'(cnt_q)) * A_STRIDE + 32'(kt_q));
  assign y_we  = (state_q == SA_POST) && (cnt_q >= CNT_W'(3));
  assign y_rec = $clog2(Y_RECS)'((32'({mb_q, 4'd0}) + 32'(cnt_q) - 32'd3) * W_STRIDE + 32'(nt_q));

  // Position and validity of the weight row that arrives this cycle.
  always_ff @(posedge clk) begin
    if (w_re) begin
      wl_row_q <= ARR_L'(cnt_q);
      w_row_ok <= (w_k < k_q);
      for (int i = 0; i < ARR; i++) w_col_ok[i] <= ((32'(wnt_q) << ARR_L) + i) < 32'(n_q);
    end
  end

  // Masking: A lanes and weights outside the matrices count as 0 (NUM-013).
  always_comb begin
    for (int i = 0; i < ARR; i++) begin
      a_data[i] = (((32'(kt_q) << ARR_L) + i) < 32'(k_q)) ? a_rd[8*i +: 8] : 8'd0;
      w_data[i] = (w_row_ok && w_col_ok[i]) ? w_rd[8*i +: 8] : 8'd0;
    end
    wload_row = '0;
    if (wl_en_q) wload_row[wl_row_q] = 1'b1;
  end

  sa_ram #(.NB(NB), .RECORDS(A_RECS)) u_mem_a (
    .clk, .wwe(mw_en && (mw_code == MEM_SA_A)), .waddr($clog2(A_RECS*NB)'(mw_addr)), .wdata(mw_data),
    .rwe(1'b0), .rwaddr('0), .rwdata('0),
    .re(a_re), .raddr(a_rec), .rdata(a_rd)
  );

  sa_ram #(.NB(NB), .RECORDS(W_RECS)) u_mem_w (
    .clk, .wwe(mw_en && (mw_code == MEM_SA_W)), .waddr($clog2(W_RECS*NB)'(mw_addr)), .wdata(mw_data),
    .rwe(1'b0), .rwaddr('0), .rwdata('0),
    .re(w_re), .raddr(w_rec), .rdata(w_rd)
  );

  sa_array #(.ARR(ARR), .SW(SW)) u_array (
    .clk, .wload_row, .w_data, .swap(state_q == SA_SWAP), .a_data, .sum
  );

  // Accumulator bank: first K tile loads, later tiles add; wraps at 32 bits.
  always_ff @(posedge clk) begin
    if ((state_q == SA_STREAM) && (cnt_q >= CNT_W'(2 * ARR))) begin
      for (int c = 0; c < ARR; c++) begin
        acc_q[4'(cnt_q - CNT_W'(2 * ARR))][c] <=
          ((kt_q == '0) ? 32'd0 : acc_q[4'(cnt_q - CNT_W'(2 * ARR))][c]) + 32'($signed(sum[c]));
      end
    end
  end

  // SA_P: word 0 of a record holds bias and mult, word 1 the shift (MEM-002).
  always_ff @(posedge clk) begin
    if (mw_en && (mw_code == MEM_SA_P)) begin
      if (!mw_addr[0]) begin
        bias_mem[mw_addr[6:1]] <= mw_data[31:0];
        mult_mem[mw_addr[6:1]] <= mw_data[62:32];
      end else begin
        shift_mem[mw_addr[6:1]] <= mw_data[5:0];
      end
    end
  end

  // Accumulator row and parameters of the columns of the current tile.
  always_comb begin
    acc_row = acc_q[4'(cnt_q)];
    for (int c = 0; c < ARR; c++) begin
      bias_row[c]  = bias_mem[6'((32'(nt_q) << ARR_L) + c)];
      mult_row[c]  = mult_mem[6'((32'(nt_q) << ARR_L) + c)];
      shift_row[c] = shift_mem[6'((32'(nt_q) << ARR_L) + c)];
    end
  end

  sa_post #(.ARR(ARR)) u_post (
    .clk, .acc(acc_row), .bias(bias_row), .mult(mult_row), .shift(shift_row),
    .out_zp(zp_q), .act_min(amin_q), .act_max(amax_q), .y(y_row)
  );

  // Lanes at or beyond column N are written as 0 (NUM-014).
  always_comb begin
    for (int c = 0; c < ARR; c++) y_data[c] = (((32'(nt_q) << ARR_L) + c) < 32'(n_q)) ? y_row[c] : 8'd0;
  end

  // SA_Y: written by the array, read by the DMA one word at a time.
  logic [NB*64-1:0] y_rd;
  logic             y_sel_q;

  sa_ram #(.NB(NB), .RECORDS(Y_RECS)) u_mem_y (
    .clk, .wwe(1'b0), .waddr('0), .wdata('0),
    .rwe(y_we), .rwaddr(y_rec), .rwdata(y_data),
    .re(mr_en), .raddr($clog2(Y_RECS)'(32'(mr_addr) / NB)), .rdata(y_rd)
  );

  // Word of the record that was asked for.
  always_ff @(posedge clk) begin
    if (mr_en) y_sel_q <= (NB == 2) && mr_addr[0];
  end

  assign mr_data = 64'(y_rd >> (y_sel_q ? (NB*64 - 64) : 0));

endmodule
