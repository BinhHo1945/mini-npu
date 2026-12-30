// =============================================================================
// Purpose   : Top level of the NPU: AXI4-Lite command port, two command queues,
//             AXI4 DMA engine, systolic array core and vector unit.
// Parameters: ARR - systolic array dimension, 8 or 16.
//             PAR - vector unit parallelism, 8 or 16.
// Ports     : as in spec section 3 (clk, rst_n, s_axil_*, m_axi_*, and the
//             status pins cu_busy, dma_busy, err).
// Operation : npu_regs takes register accesses and PUSH, npu_sched queues and
//             issues commands, npu_dma moves data between the AXI4 port and the
//             memories inside sa_core and vu_top. A compute command holds
//             cu_busy for T + 2 cycles, T as in spec 8.3.
// =============================================================================
module npu_top #(
  parameter int ARR = 8,
  parameter int PAR = 8
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        s_axil_awvalid,
  output logic        s_axil_awready,
  input  logic [7:0]  s_axil_awaddr,
  input  logic        s_axil_wvalid,
  output logic        s_axil_wready,
  input  logic [31:0] s_axil_wdata,
  input  logic [3:0]  s_axil_wstrb,
  output logic        s_axil_bvalid,
  input  logic        s_axil_bready,
  output logic [1:0]  s_axil_bresp,
  input  logic        s_axil_arvalid,
  output logic        s_axil_arready,
  input  logic [7:0]  s_axil_araddr,
  output logic        s_axil_rvalid,
  input  logic        s_axil_rready,
  output logic [31:0] s_axil_rdata,
  output logic [1:0]  s_axil_rresp,
  output logic        m_axi_awvalid,
  input  logic        m_axi_awready,
  output logic [31:0] m_axi_awaddr,
  output logic [7:0]  m_axi_awlen,
  output logic [2:0]  m_axi_awsize,
  output logic [1:0]  m_axi_awburst,
  output logic        m_axi_wvalid,
  input  logic        m_axi_wready,
  output logic [63:0] m_axi_wdata,
  output logic [7:0]  m_axi_wstrb,
  output logic        m_axi_wlast,
  input  logic        m_axi_bvalid,
  output logic        m_axi_bready,
  input  logic [1:0]  m_axi_bresp,
  output logic        m_axi_arvalid,
  input  logic        m_axi_arready,
  output logic [31:0] m_axi_araddr,
  output logic [7:0]  m_axi_arlen,
  output logic [2:0]  m_axi_arsize,
  output logic [1:0]  m_axi_arburst,
  input  logic        m_axi_rvalid,
  output logic        m_axi_rready,
  input  logic [63:0] m_axi_rdata,
  input  logic [1:0]  m_axi_rresp,
  input  logic        m_axi_rlast,
  output logic        cu_busy,
  output logic        dma_busy,
  output logic        err
);
  import npu_pkg::*;

  logic [CMD_W-1:0] cmd, cu_cmd, dma_cmd;
  logic             push_valid, cu_issue, dma_issue, idle;
  logic [1:0]       push_reason;
  logic [LVL_W-1:0] qlevel_dma, qlevel_cu;
  logic [31:0]      done_cnt;
  logic             dma_done, fail, fail_write;
  logic [1:0]       fail_resp;
  logic [31:0]      fail_addr;
  logic             mw_en, mw_stall, mr_en;
  logic [2:0]       mw_code, mr_code;
  logic [12:0]      mw_addr, mr_addr;
  logic [63:0]      mw_data, mr_data, sa_mr_data, vu_mr_data;
  logic             is_gemm, sa_done, vu_done, mr_sa_q;

  // Register file, command check and queues.
  npu_regs u_regs (.*);

  npu_cmd_check #(.ARR(ARR)) u_check (
    .cmd, .err, .dma_full(qlevel_dma == LVL_W'(QDEPTH)), .cu_full(qlevel_cu == LVL_W'(QDEPTH)),
    .reason(push_reason)
  );

  npu_sched u_sched (
    .clk, .rst_n, .push(push_valid), .cmd, .fail, .cu_done(sa_done || vu_done), .dma_done,
    .cu_issue, .cu_cmd, .dma_issue, .dma_cmd, .cu_busy, .dma_busy,
    .qlevel_dma, .qlevel_cu, .done_cnt, .idle
  );

  // DMA engine.
  npu_dma #(.ARR(ARR)) u_dma (
    .start(dma_issue), .cmd(dma_cmd), .done(dma_done), .*
  );

  // Compute cores; the opcode selects the one that starts.
  assign is_gemm = (cu_cmd[3:0] == OPC_GEMM);

  sa_core #(.ARR(ARR)) u_sa (
    .clk, .rst_n, .start(cu_issue && is_gemm), .cmd(cu_cmd), .done(sa_done),
    .mw_en, .mw_code, .mw_addr, .mw_data,
    .mr_en(mr_en && (mr_code == MEM_SA_Y)), .mr_addr, .mr_data(sa_mr_data)
  );

  vu_top #(.PAR(PAR)) u_vu (
    .clk, .rst_n, .start(cu_issue && !is_gemm), .cmd(cu_cmd), .done(vu_done),
    .mw_en, .mw_code, .mw_addr, .mw_data, .mw_stall,
    .mr_en, .mr_code, .mr_addr, .mr_data(vu_mr_data)
  );

  // DMA read data comes from the memory that was addressed.
  always_ff @(posedge clk) begin
    if (mr_en) mr_sa_q <= (mr_code == MEM_SA_Y);
  end

  assign mr_data = mr_sa_q ? sa_mr_data : vu_mr_data;

endmodule
