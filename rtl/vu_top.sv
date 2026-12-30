// =============================================================================
// Purpose   : Vector unit: LINEAR, ATTN, ADD, LN and GELU (spec 7.2 to 7.5)
//             with the memories VU_T, VU_W, VU_P and VU_ST.
// Source    : adapted from flash-attention-engine, commit
//             360aba1044d612fe2a4dec2277a4a9b9b4168fed.
// Parameters: PAR - keys per attention tile and columns per matrix-multiply
//                   cycle, 8 or 16.
// Ports     : clk, rst_n  in  - clock, asynchronous active-low reset.
//             start, cmd  in  - issue a vector command.
//             done        out - completion cycle, T + 1 cycles after start.
//             mw_en, mw_code, mw_addr, mw_data in - DMA word write.
//             mw_stall    out - the addressed memory is written by the engine.
//             mr_en, mr_code, mr_addr in, mr_data out - DMA word read.
// Operation : One controller runs the command row by row on shared units: PAR
//             dot-product units, the online softmax state, a 64-lane vector
//             unit, one square root and one divider. Per row: LINEAR
//             kb * (1 + 64/PAR) + 2, ATTN 40 + 4 * ceil(valid / PAR), ADD 3,
//             LN 62, GELU 4 cycles. The engine always has priority: only a DMA
//             write to VU_T can be held back, and only for the write cycle.
// =============================================================================
module vu_top
  import vu_pkg::*;
  import npu_pkg::*;
#(
  parameter int PAR = 8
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
  output logic             mw_stall,
  input  logic             mr_en,
  input  logic [2:0]       mr_code,
  input  logic [12:0]      mr_addr,
  output logic [63:0]      mr_data
);

  // A command uses only some fields; the others have no effect (spec 6.1).
  // verilator lint_off UNUSEDSIGNAL
  logic [31:0]       c0, c1, c2, c3, c4;
  // verilator lint_on UNUSEDSIGNAL
  cfg_t              cfg_in;
  // The sequencing fields of cfg are used inside the controller only.
  // verilator lint_off UNUSEDSIGNAL
  cfg_t              cfg;
  // verilator lint_on UNUSEDSIGNAL
  state_e            state;
  logic              eng_rd_en, eng_wr_en;
  logic [ADDR_W-1:0] eng_rd_addr, eng_wr_addr;
  logic [ROW_W-1:0]  eng_wr_data;
  logic [ROW_W-1:0]  mem_row;
  logic [PAR-1:0][ROW_W-1:0] w_tile;
  logic [PAR-1:0][DOT_W-1:0] dot;
  logic              w_rd_en;
  logic [ADDR_W-1:0] w_rd_addr;
  logic [5:0]        col;
  logic              first_chunk;
  logic [D-1:0][15:0] p_gamma;
  logic [D-1:0][31:0] p_bias;
  logic [RAD_W-1:0]  radicand;
  logic [ROOT_W-1:0] root_next;
  logic              sqrt_last, div_last;
  logic [RC_W-1:0]   quot;
  logic              div_start;
  logic              first_tile, upd;
  logic [PAR-1:0]    kmask, vmask;
  logic [5:0]        row;
  logic [E_W-1:0]    r;
  logic [PAR-1:0][E_W-1:0]   e;
  logic signed [X_W-1:0]     m;
  logic [L_W-1:0]    l_next;
  logic [PAR-1:0][ROW_W-1:0] t_tile, dot_b;
  logic [ROW_W-1:0]  row_q, dot_a;
  logic              attn_score;
  logic [DEN_W-1:0]  div_den;
  logic [63:0]       t_dma_data, st_data;
  logic              mr_st_q;

  // Command fields (spec 6.1). Opcodes LINEAR..GELU map to the engine codes 0..4.
  assign {c4, c3, c2, c1, c0} = cmd;
  assign cfg_in = '{op: 3'(c0[3:0] - 4'(OPC_LINEAR)), s: c0[10:4], causal: c0[11],
                    src_a: c0[15:12], src_b: c0[19:16], src_c: c0[23:20], dst: c0[27:24],
                    wsel: c0[31:28], kb: c1[2:0], psel: c1[7:4], shift: c1[13:8],
                    mult: c1[31:16], mult_b: c2[15:0], gelu_b: c2[25:16], gelu_k: c3[19:0]};

  vu_ctrl #(.PAR(PAR)) u_ctrl (
    .clk, .rst_n, .start, .cfg_in, .done, .cfg, .state,
    .rd_en(eng_rd_en), .rd_addr(eng_rd_addr),
    .wr_en(eng_wr_en), .wr_addr(eng_wr_addr), .w_rd_en, .w_rd_addr, .col,
    .first_chunk, .first_tile, .kmask, .row, .sqrt_last, .div_last
  );

  // A DMA write to VU_T waits while the engine writes a row (QUE-008).
  assign mw_stall = (mw_code == MEM_VU_T) && eng_wr_en;

  vu_bank_mem #(.PAR(PAR)) u_tmem (
    .clk,
    .wr_en(eng_wr_en), .wr_addr(eng_wr_addr), .wr_data(eng_wr_data),
    .rd_en(eng_rd_en), .rd_addr(eng_rd_addr), .rd_row(mem_row), .rd_tile(t_tile),
    .dma_we(mw_en && (mw_code == MEM_VU_T)), .dma_waddr(mw_addr), .dma_wdata(mw_data),
    .dma_re(mr_en && (mr_code == MEM_VU_T)), .dma_raddr(mr_addr), .dma_rdata(t_dma_data)
  );

  // The weight memory is read by column group only and never read by DMA.
  // verilator lint_off PINCONNECTEMPTY
  vu_bank_mem #(.PAR(PAR)) u_wmem (
    .clk,
    .wr_en(1'b0), .wr_addr('0), .wr_data('0),
    .rd_en(w_rd_en), .rd_addr(w_rd_addr), .rd_row(), .rd_tile(w_tile),
    .dma_we(mw_en && (mw_code == MEM_VU_W)), .dma_waddr(mw_addr), .dma_wdata(mw_data),
    .dma_re(1'b0), .dma_raddr('0), .dma_rdata()
  );
  // verilator lint_on PINCONNECTEMPTY

  // VU_P record: gamma in bytes 0-1, bias in bytes 4-7 (MEM-004).
  vu_param_mem u_pmem (
    .clk,
    .wr_en(mw_en && (mw_code == MEM_VU_P)), .wr_addr(mw_addr[ADDR_W-1:0]),
    .wr_gamma(mw_data[15:0]), .wr_bias(mw_data[63:32]),
    .rd_set(cfg.psel), .rd_gamma(p_gamma), .rd_bias(p_bias)
  );

  // The dot-product units are shared: LINEAR multiplies the tensor row by
  // weight columns, ATTN the query by the keys. Masked keys are zeroed where
  // they leave the memory (NUM-072).
  assign attn_score = (state == ST_ATT_P1);
  assign dot_a      = attn_score ? row_q : mem_row;

  // Second operand of each dot-product unit.
  always_comb begin
    for (int p = 0; p < PAR; p++) begin
      dot_b[p] = attn_score ? (kmask[p] ? t_tile[p] : '0) : w_tile[p];
    end
  end

  vu_dot_array #(.PAR(PAR)) u_dot (.a(dot_a), .b(dot_b), .dot);

  vu_softmax #(.PAR(PAR)) u_softmax (
    .clk, .rst_n, .state, .mult(cfg.mult), .shift(cfg.shift), .kmask,
    .score(dot), .upd, .r, .e, .vmask, .m, .l_next
  );

  // Status is written with the row (NUM-035).
  vu_status_mem u_smem (
    .clk, .wr_en(state == ST_ATT_WR), .wr_row(row), .wr_m(m), .wr_l(l_next),
    .rd_en(mr_en && (mr_code == MEM_VU_ST)), .rd_row(mr_addr[5:0]), .rd_data(st_data)
  );

  vu_isqrt u_sqrt (
    .clk, .rst_n, .start(state == ST_LN_STAT), .radicand,
    .last(sqrt_last), .root_next
  );

  // LN loads the square root in its last cycle; ATTN loads l in the cycle of
  // the last tile update.
  assign div_start = sqrt_last || ((state == ST_ATT_DIV) && upd);
  assign div_den   = (state == ST_ATT_DIV) ? l_next : DEN_W'(root_next);

  vu_divider u_div (.clk, .rst_n, .start(div_start), .den(div_den), .last(div_last), .quot);

  vu_vec_unit #(.PAR(PAR)) u_vec (
    .clk, .state, .first_chunk, .first_tile, .v_tile(t_tile), .upd, .r, .e,
    .vmask, .row_q, .mult(cfg.mult), .mult_b(cfg.mult_b), .shift(cfg.shift),
    .gelu_b(cfg.gelu_b), .gelu_k(cfg.gelu_k), .mem_row, .col, .dot, .bias(p_bias),
    .gamma(p_gamma), .rc(quot), .radicand,
    .wr_data(eng_wr_data)
  );

  // Which memory the last DMA read went to.
  always_ff @(posedge clk) begin
    if (mr_en) mr_st_q <= (mr_code == MEM_VU_ST);
  end

  assign mr_data = mr_st_q ? st_data : t_dma_data;

endmodule
