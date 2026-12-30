// =============================================================================
// Purpose   : DMA and compute queues, command issue, FENCE retirement, busy
//             flags and the completed-command counter.
// Ports     : clk, rst_n   in  - clock, asynchronous active-low reset.
//             push, cmd    in  - accepted command and its words.
//             fail         in  - DMA bus error: drop both queues (ERR-011).
//             cu_done      in  - last cycle of the compute command.
//             dma_done     in  - last cycle of the DMA command.
//             cu_issue, cu_cmd   out - compute command starts this cycle.
//             dma_issue, dma_cmd out - DMA command starts this cycle.
//             cu_busy, dma_busy  out - command executing, issue cycle included.
//             qlevel_dma/cu      out - queue levels.
//             done_cnt     out - completed commands, wraps.
//             idle         out - nothing queued or executing (REG-004).
// Operation : A command is issued in the first cycle in which it is at the head
//             of its queue and its engine is free; it leaves the queue at the
//             end of that cycle. A FENCE sits in both queues and retires in one
//             cycle when both heads are FENCE and both engines are free.
// =============================================================================
module npu_sched
  import npu_pkg::*;
(
  input  logic             clk,
  input  logic             rst_n,
  input  logic             push,
  input  logic [CMD_W-1:0] cmd,
  input  logic             fail,
  input  logic             cu_done,
  input  logic             dma_done,
  output logic             cu_issue,
  output logic [CMD_W-1:0] cu_cmd,
  output logic             dma_issue,
  output logic [CMD_W-1:0] dma_cmd,
  output logic             cu_busy,
  output logic             dma_busy,
  output logic [LVL_W-1:0] qlevel_dma,
  output logic [LVL_W-1:0] qlevel_cu,
  output logic [31:0]      done_cnt,
  output logic             idle
);

  logic cu_run_q, dma_run_q;
  logic cu_head_v, dma_head_v;
  logic cu_head_f, dma_head_f;
  logic fence_go;
  logic cu_cpl, dma_cpl;
  logic push_cu, push_dma;
  logic is_fence, is_xfer;

  // Queue selection of the pushed command.
  assign is_fence = (cmd[3:0] == OPC_FENCE);
  assign is_xfer  = (cmd[3:0] == OPC_LOAD) || (cmd[3:0] == OPC_STORE);
  assign push_dma = push && (is_fence || is_xfer);
  assign push_cu  = push && !is_xfer;

  // Head decode, issue and FENCE retirement (QUE-004, TIM-010, TIM-013).
  assign cu_head_v  = (qlevel_cu != '0);
  assign dma_head_v = (qlevel_dma != '0);
  assign cu_head_f  = cu_head_v && (cu_cmd[3:0] == OPC_FENCE);
  assign dma_head_f = dma_head_v && (dma_cmd[3:0] == OPC_FENCE);
  assign fence_go   = cu_head_f && dma_head_f && !cu_run_q && !dma_run_q;
  assign cu_issue   = cu_head_v && !cu_head_f && !cu_run_q;
  assign dma_issue  = dma_head_v && !dma_head_f && !dma_run_q;

  // Busy from the issue cycle to the completion cycle.
  assign cu_busy  = cu_issue || cu_run_q;
  assign dma_busy = dma_issue || dma_run_q;
  assign idle     = !cu_head_v && !dma_head_v && !cu_busy && !dma_busy;

  // Completions counted in this cycle; a failed DMA command does not count.
  assign cu_cpl  = cu_run_q && cu_done;
  assign dma_cpl = dma_run_q && dma_done && !fail;

  npu_fifo u_q_dma (
    .clk, .rst_n, .flush(fail), .push(push_dma), .din(cmd),
    .pop(dma_issue || fence_go), .head(dma_cmd), .level(qlevel_dma)
  );

  npu_fifo u_q_cu (
    .clk, .rst_n, .flush(fail), .push(push_cu), .din(cmd),
    .pop(cu_issue || fence_go), .head(cu_cmd), .level(qlevel_cu)
  );

  // Engine occupancy and DONE_CNT.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cu_run_q  <= 1'b0;
      dma_run_q <= 1'b0;
      done_cnt  <= '0;
    end else begin
      if (cu_issue)     cu_run_q <= 1'b1;
      else if (cu_done) cu_run_q <= 1'b0;
      if (fail || dma_done) dma_run_q <= 1'b0;
      else if (dma_issue)   dma_run_q <= 1'b1;
      done_cnt <= done_cnt + 32'(cu_cpl) + 32'(dma_cpl) + 32'(fence_go);
    end
  end

endmodule
