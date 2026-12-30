// =============================================================================
// Purpose   : Validity check of the command in CMD0-CMD4 and of queue space,
//             evaluated for the PUSH register (spec 9.1).
// Parameters: ARR     - systolic array dimension, 8 or 16.
// Ports     : cmd       [159:0] in - CMD4..CMD0.
//             err                in - a bus error is latched.
//             dma_full, cu_full  in - the queue holds 16 entries.
//             reason       [1:0] out - first matching REJECT value, 0 if none.
// Operation : Combinational, so the check sees the state before the edge that
//             accepts the PUSH.
// =============================================================================
module npu_cmd_check
  import npu_pkg::*;
#(
  parameter int ARR = 8
) (
  input  logic [CMD_W-1:0] cmd,
  input  logic             err,
  input  logic             dma_full,
  input  logic             cu_full,
  output logic [1:0]       reason
);

  // A command uses only some fields; the others have no effect (spec 6.1).
  // verilator lint_off UNUSEDSIGNAL
  logic [31:0] c0, c1, c2, c3, c4;
  // verilator lint_on UNUSEDSIGNAL
  logic [3:0]  opc;
  logic [2:0]  code;
  logic        is_dma, is_vu;
  logic        dir_ok, xfer_bad, gemm_bad, vu_bad, invalid, full;
  logic [15:0] nrec, nrow;
  logic [33:0] last_rec;
  logic [49:0] ext_end;
  logic [6:0]  rec_bytes, s_rows;
  logic [2:0]  kb;

  assign {c4, c3, c2, c1, c0} = cmd;
  assign opc    = c0[3:0];
  assign code   = c0[6:4];
  assign is_dma = (opc == OPC_LOAD) || (opc == OPC_STORE);
  assign is_vu  = (opc >= OPC_LINEAR) && (opc <= OPC_GELU);
  assign nrec   = c3[15:0];
  assign nrow   = c3[31:16];

  // LOAD/STORE: direction, empty transfer and both address ranges (ERR-003).
  assign dir_ok    = (opc == OPC_LOAD)
                     ? ((code != MEM_SA_Y) && (code != MEM_VU_ST))
                     : ((code == MEM_SA_Y) || (code == MEM_VU_T) || (code == MEM_VU_ST));
  assign rec_bytes = 7'(7'd8 << mem_wpr_log2(code, ARR));
  assign last_rec  = 34'(c0[31:16]) + 34'(32'(nrow - 16'd1) * 32'(c4[15:0])) + 34'(nrec) - 34'd1;
  assign ext_end   = 50'(c1) + 50'(48'(nrow - 16'd1) * 48'(c2)) + 50'(23'(nrec) * 23'(rec_bytes));
  assign xfer_bad  = !dir_ok || (nrec == 16'd0) || (nrow == 16'd0) ||
                     (last_rec >= 34'(mem_records(code, ARR))) || (ext_end > 50'h1_0000_0000);

  // GEMM dimensions (ERR-004).
  assign gemm_bad = (c1[15:0] == 16'd0) || (c1[15:0] > 16'(SA_M_MAX)) ||
                    (c1[31:16] == 16'd0) || (c1[31:16] > 16'(SA_K_MAX)) ||
                    (c2[15:0] == 16'd0) || (c2[15:0] > 16'(SA_N_MAX));

  // Vector unit fields (ERR-005 to ERR-007).
  assign s_rows = c0[10:4];
  assign kb     = c1[2:0];
  always_comb begin
    vu_bad = (s_rows == 7'd0) || (s_rows > 7'd64);
    if (opc == OPC_LINEAR) begin
      vu_bad |= (kb == 3'd0) || (kb > 3'd4) ||
                (5'(c0[15:12]) + 5'(kb) > 5'd16) || (5'(c0[31:28]) + 5'(kb) > 5'd16);
    end
    if (opc == OPC_ATTN) begin
      vu_bad |= (c0[27:24] == c0[19:16]) || (c0[27:24] == c0[23:20]);
    end
  end

  // Invalid command and full target queue; FENCE needs room in both.
  assign invalid = (opc > OPC_GELU) || (is_dma && xfer_bad) ||
                   ((opc == OPC_GEMM) && gemm_bad) || (is_vu && vu_bad);
  assign full    = (opc == OPC_FENCE) ? (dma_full || cu_full) : is_dma ? dma_full : cu_full;

  // Priority of the rejection reasons.
  always_comb begin
    if (err)          reason = REJ_ERR;
    else if (invalid) reason = REJ_CMD;
    else if (full)    reason = REJ_FULL;
    else              reason = REJ_NONE;
  end

endmodule
