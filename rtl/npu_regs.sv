// =============================================================================
// Purpose   : AXI4-Lite slave and register file: command registers, PUSH
//             handshake, rejection code and bus error latch.
// Ports     : clk, rst_n         in  - clock, asynchronous active-low reset.
//             s_axil_*           -   - AXI4-Lite slave (spec 3.3).
//             cmd          [159:0] out - CMD4..CMD0.
//             push_reason  [1:0] in  - rejection that applies to cmd now, 0 none.
//             push_valid         out - an accepted PUSH is taken this cycle.
//             fail               in  - a DMA burst failed in this cycle.
//             fail_resp [1:0], fail_write, fail_addr [31:0] in - its details.
//             idle, cu_busy, dma_busy in - STATUS bits.
//             qlevel_dma/cu [4:0], done_cnt [31:0] in - QLEVEL and DONE_CNT.
//             err                out - a bus error is latched.
// Operation : A write is accepted when awvalid and wvalid are both 1 and no
//             response is pending; a read when no read data is pending. The
//             response follows one cycle later (TIM-001 to TIM-004). Register
//             updates take effect from the cycle after the accepted access.
// =============================================================================
module npu_regs
  import npu_pkg::*;
(
  input  logic              clk,
  input  logic              rst_n,

  input  logic              s_axil_awvalid,
  output logic              s_axil_awready,
  input  logic [7:0]        s_axil_awaddr,
  input  logic              s_axil_wvalid,
  output logic              s_axil_wready,
  input  logic [31:0]       s_axil_wdata,
  input  logic [3:0]        s_axil_wstrb,
  output logic              s_axil_bvalid,
  input  logic              s_axil_bready,
  output logic [1:0]        s_axil_bresp,
  input  logic              s_axil_arvalid,
  output logic              s_axil_arready,
  input  logic [7:0]        s_axil_araddr,
  output logic              s_axil_rvalid,
  input  logic              s_axil_rready,
  output logic [31:0]       s_axil_rdata,
  output logic [1:0]        s_axil_rresp,

  output logic [CMD_W-1:0]  cmd,
  input  logic [1:0]        push_reason,
  output logic              push_valid,

  input  logic              fail,
  input  logic [1:0]        fail_resp,
  input  logic              fail_write,
  input  logic [31:0]       fail_addr,

  input  logic              idle,
  input  logic              cu_busy,
  input  logic              dma_busy,
  input  logic [LVL_W-1:0]  qlevel_dma,
  input  logic [LVL_W-1:0]  qlevel_cu,
  input  logic [31:0]       done_cnt,
  output logic              err
);

  // Word offsets (address bits [7:2]).
  localparam logic [5:0] W_ID     = 6'h00;
  localparam logic [5:0] W_CTRL   = 6'h01;
  localparam logic [5:0] W_STATUS = 6'h02;
  localparam logic [5:0] W_ERRA   = 6'h03;
  localparam logic [5:0] W_REJECT = 6'h04;
  localparam logic [5:0] W_QLEVEL = 6'h05;
  localparam logic [5:0] W_DONE   = 6'h06;
  localparam logic [5:0] W_CMD0   = 6'h08;
  localparam logic [5:0] W_PUSH   = 6'h0D;

  logic        wr_acc, rd_acc;
  logic        wr_aligned, is_cmd_w, is_cmd_r, wr_legal;
  logic        is_push, is_ctrl;
  logic [5:0]  wr_word, rd_word;
  logic [2:0]  wr_idx, rd_idx;
  logic [31:0] cmd_q [CMD_WORDS];
  logic [1:0]  reject_q, eresp_q;
  logic        ewrite_q;
  logic [31:0] eaddr_q;
  logic [31:0] rd_data;
  logic        rd_bad;

  // Handshakes: ready is 0 during reset (RST-001).
  assign wr_acc         = rst_n && s_axil_awvalid && s_axil_wvalid && !s_axil_bvalid;
  assign rd_acc         = rst_n && s_axil_arvalid && !s_axil_rvalid;
  assign s_axil_awready = wr_acc;
  assign s_axil_wready  = wr_acc;
  assign s_axil_arready = rd_acc;

  // Write decode (REG-001).
  assign wr_word    = s_axil_awaddr[7:2];
  assign wr_idx     = 3'(wr_word - W_CMD0);
  assign wr_aligned = (s_axil_awaddr[1:0] == 2'b00) && (s_axil_wstrb == 4'hF);
  assign is_cmd_w   = (wr_word >= W_CMD0) && (wr_word < W_PUSH);
  assign is_push    = wr_aligned && (wr_word == W_PUSH);
  assign is_ctrl    = wr_aligned && (wr_word == W_CTRL);
  assign wr_legal   = wr_aligned && (is_cmd_w || (wr_word == W_PUSH) || (wr_word == W_CTRL));
  assign push_valid = wr_acc && is_push && (push_reason == REJ_NONE);

  // Command words packed for the queues.
  always_comb begin
    for (int i = 0; i < CMD_WORDS; i++) cmd[32*i +: 32] = cmd_q[i];
  end

  // Read multiplexer: value of the register in the accepting cycle (TIM-004).
  assign rd_word  = s_axil_araddr[7:2];
  assign rd_idx   = 3'(rd_word - W_CMD0);
  assign is_cmd_r = (rd_word >= W_CMD0) && (rd_word < W_PUSH);
  always_comb begin
    rd_data = '0;
    rd_bad  = 1'b0;
    case (rd_word)
      W_ID:     rd_data = ID_VALUE;
      W_STATUS: rd_data = {25'd0, ewrite_q, eresp_q, dma_busy, cu_busy, err, idle};
      W_ERRA:   rd_data = eaddr_q;
      W_REJECT: rd_data = {30'd0, reject_q};
      W_QLEVEL: rd_data = {19'd0, qlevel_cu, 3'd0, qlevel_dma};
      W_DONE:   rd_data = done_cnt;
      default: begin
        if (is_cmd_r) rd_data = cmd_q[rd_idx];
        else          rd_bad  = 1'b1;
      end
    endcase
    // Unaligned reads return zero and an error (REG-002).
    if (s_axil_araddr[1:0] != 2'b00) begin
      rd_data = '0;
      rd_bad  = 1'b1;
    end
  end

  // Command registers, response channels and rejection code.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < CMD_WORDS; i++) cmd_q[i] <= '0;
      s_axil_bvalid <= 1'b0;
      s_axil_bresp  <= RESP_OKAY;
      s_axil_rvalid <= 1'b0;
      s_axil_rresp  <= RESP_OKAY;
      s_axil_rdata  <= '0;
      reject_q      <= REJ_NONE;
    end else begin
      if (wr_acc) begin
        s_axil_bvalid <= 1'b1;
        s_axil_bresp  <= (!wr_legal || (is_push && (push_reason != REJ_NONE))) ? RESP_SLVERR
                                                                              : RESP_OKAY;
        if (wr_aligned && is_cmd_w) cmd_q[wr_idx] <= s_axil_wdata;
        if (is_push && (push_reason != REJ_NONE)) reject_q <= push_reason;
      end else if (s_axil_bready) begin
        s_axil_bvalid <= 1'b0;
      end
      if (rd_acc) begin
        s_axil_rvalid <= 1'b1;
        s_axil_rresp  <= rd_bad ? RESP_SLVERR : RESP_OKAY;
        s_axil_rdata  <= rd_data;
      end else if (s_axil_rready) begin
        s_axil_rvalid <= 1'b0;
      end
    end
  end

  // Bus error latch: set by a failing burst, cleared by CTRL bit 0 (ERR-011, ERR-015).
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      err      <= 1'b0;
      eresp_q  <= '0;
      ewrite_q <= 1'b0;
      eaddr_q  <= '0;
    end else if (fail) begin
      err      <= 1'b1;
      eresp_q  <= fail_resp;
      ewrite_q <= fail_write;
      eaddr_q  <= fail_addr;
    end else if (wr_acc && is_ctrl && s_axil_wdata[0] && err) begin
      err      <= 1'b0;
      eresp_q  <= '0;
      ewrite_q <= 1'b0;
      eaddr_q  <= '0;
    end
  end

endmodule
