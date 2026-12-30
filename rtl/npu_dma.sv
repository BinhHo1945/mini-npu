// =============================================================================
// Purpose   : DMA engine: 2D LOAD and STORE between the AXI4 master port and
//             the internal memories, with byte-aligned external addresses.
// Parameters: ARR        - systolic array dimension (sets the record size).
// Ports     : clk, rst_n     in  - clock, asynchronous active-low reset.
//             start, cmd     in  - issue a LOAD or STORE.
//             done           out - last R or B handshake of a good command.
//             fail           out - last handshake of a failing burst.
//             fail_resp/write/addr out - its response, channel and address.
//             mw_en/code/addr/data out - write one 64-bit word internally.
//             mw_stall       in  - the addressed memory cannot take a write.
//             mr_en/code/addr out, mr_data in - read one 64-bit word; data
//                              follows one cycle later and is held.
//             m_axi_*        -   - AXI4 master (spec 3.4).
// Operation : A row has nrec records, a whole number of 64-bit words. Rows are
//             moved one at a time. With a byte offset o = address mod 8, each
//             bus word is assembled from two neighbouring row words, so LOAD
//             moves one beat per cycle and STORE one beat per two cycles.
//             Bursts are cut at 16 beats and at 4 KB boundaries (DMA-004) and
//             only one is outstanding (DMA-007). A command is busy for at most
//             2*beats + 8*bursts + 4*nrow + 16 cycles with a fast memory.
// =============================================================================
module npu_dma
  import npu_pkg::*;
#(
  parameter int ARR = 8
) (
  input  logic             clk,
  input  logic             rst_n,

  input  logic             start,
  input  logic [CMD_W-1:0] cmd,
  output logic             done,
  output logic             fail,
  output logic [1:0]       fail_resp,
  output logic             fail_write,
  output logic [31:0]      fail_addr,

  output logic             mw_en,
  output logic [2:0]       mw_code,
  output logic [12:0]      mw_addr,
  output logic [63:0]      mw_data,
  input  logic             mw_stall,
  output logic             mr_en,
  output logic [2:0]       mr_code,
  output logic [12:0]      mr_addr,
  input  logic [63:0]      mr_data,

  output logic             m_axi_awvalid,
  input  logic             m_axi_awready,
  output logic [31:0]      m_axi_awaddr,
  output logic [7:0]       m_axi_awlen,
  output logic [2:0]       m_axi_awsize,
  output logic [1:0]       m_axi_awburst,
  output logic             m_axi_wvalid,
  input  logic             m_axi_wready,
  output logic [63:0]      m_axi_wdata,
  output logic [7:0]       m_axi_wstrb,
  output logic             m_axi_wlast,
  input  logic             m_axi_bvalid,
  output logic             m_axi_bready,
  input  logic [1:0]       m_axi_bresp,
  output logic             m_axi_arvalid,
  input  logic             m_axi_arready,
  output logic [31:0]      m_axi_araddr,
  output logic [7:0]       m_axi_arlen,
  output logic [2:0]       m_axi_arsize,
  output logic [1:0]       m_axi_arburst,
  input  logic             m_axi_rvalid,
  output logic             m_axi_rready,
  input  logic [63:0]      m_axi_rdata,
  input  logic [1:0]       m_axi_rresp,
  input  logic             m_axi_rlast
);

  localparam int BURST_MAX = 16;
  localparam int LEFT_W    = 17;      // bus words of one row
  localparam int WIDX_W    = 16;      // row words of one row

  dma_state_e state_q, state_d;

  // A command uses only some fields; the others have no effect (spec 6.1).
  // verilator lint_off UNUSEDSIGNAL
  logic [31:0]       c0, c1, c2, c3, c4;
  // verilator lint_on UNUSEDSIGNAL
  logic              is_store_q;
  logic [2:0]        code_q;
  logic [31:0]       ext_q, stride_q;     // first byte of the current row
  logic [12:0]       base_q;              // first internal word of the row
  logic [12:0]       istride_q;           // internal row stride in words
  logic [WIDX_W-1:0] nw_q;                // words per row
  logic [15:0]       rows_q;              // rows still to move
  logic [28:0]       waddr_q;             // bus word address of the next burst/beat
  logic [2:0]        ofs_q;
  logic [LEFT_W-1:0] left_q;              // bus words left in the row
  logic [WIDX_W-1:0] widx_q;              // next internal word of the row
  logic              first_q;             // next beat is the first of the row
  logic [4:0]        beats_q;             // beats left in the burst
  logic [31:0]       baddr_q;             // AxADDR of the burst
  logic [63:0]       prev_q;              // neighbouring word of the realigner
  logic              rerr_q;
  logic [1:0]        rcode_q;

  logic [9:0]        to_4k;
  logic [4:0]        blen;
  logic              rbeat, wbeat, bresp_hs;
  logic              burst_end, row_end, cmd_end, row_load;
  logic              rfail;
  logic [31:0]       row_ext;
  logic [WIDX_W-1:0] row_nw;
  logic [1:0]        wpr_new;

  assign {c4, c3, c2, c1, c0} = cmd;

  // Burst length: rest of the row, 16, or the distance to the 4 KB boundary.
  assign to_4k = 10'd512 - 10'(waddr_q[8:0]);
  always_comb begin
    blen = 5'(BURST_MAX);
    if (left_q < LEFT_W'(BURST_MAX)) blen = 5'(left_q);
    if (to_4k < 10'(blen))           blen = 5'(to_4k);
  end

  // Handshakes of the data and response channels.
  assign rbeat    = m_axi_rvalid && m_axi_rready;
  assign wbeat    = m_axi_wvalid && m_axi_wready;
  assign bresp_hs = m_axi_bvalid && m_axi_bready;

  // A burst fails on any error beat or on an error write response (ERR-010).
  assign rfail      = rerr_q || m_axi_rresp[1];
  assign burst_end  = (rbeat && m_axi_rlast) || bresp_hs;
  assign fail       = (rbeat && m_axi_rlast && rfail) || (bresp_hs && m_axi_bresp[1]);
  assign fail_write = is_store_q;
  assign fail_resp  = is_store_q ? m_axi_bresp : (rerr_q ? rcode_q : m_axi_rresp);
  assign fail_addr  = baddr_q;

  // End of a row and of the command. A read beat still counts in left_q.
  assign row_end = burst_end && !fail && (left_q == (is_store_q ? '0 : LEFT_W'(1)));
  assign cmd_end = row_end && (rows_q == 16'd1);
  assign done    = cmd_end;

  // Next state.
  always_comb begin
    state_d = state_q;
    case (state_q)
      DMA_IDLE:  if (start) state_d = (c0[3:0] == OPC_STORE) ? DMA_AW : DMA_AR;
      DMA_AR:    if (m_axi_arready) state_d = DMA_R;
      DMA_R: begin
        if (burst_end) state_d = (fail || cmd_end) ? DMA_IDLE : DMA_AR;
      end
      DMA_AW:    if (m_axi_awready) state_d = DMA_FETCH;
      DMA_FETCH: state_d = DMA_W;
      DMA_W:     if (wbeat) state_d = m_axi_wlast ? DMA_B : DMA_FETCH;
      DMA_B: begin
        if (burst_end) state_d = (fail || cmd_end) ? DMA_IDLE : DMA_AW;
      end
      default:   state_d = DMA_IDLE;
    endcase
  end

  // State register.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) state_q <= DMA_IDLE;
    else        state_q <= state_d;
  end

  // Geometry of the row that starts at the next edge.
  assign wpr_new  = mem_wpr_log2(c0[6:4], ARR);
  assign row_load = (state_q == DMA_IDLE) ? start : (row_end && !cmd_end);
  assign row_ext  = (state_q == DMA_IDLE) ? c1 : ext_q + stride_q;
  assign row_nw   = (state_q == DMA_IDLE) ? WIDX_W'(c3[15:0] << wpr_new) : nw_q;

  // Command, row, burst and beat registers (datapath, no reset).
  always_ff @(posedge clk) begin
    if ((state_q == DMA_IDLE) && start) begin
      is_store_q <= (c0[3:0] == OPC_STORE);
      code_q     <= c0[6:4];
      stride_q   <= c2;
      base_q     <= 13'(c0[31:16] << wpr_new);
      istride_q  <= 13'(c4[15:0] << wpr_new);
      nw_q       <= row_nw;
      rows_q     <= c3[31:16];
    end else if (row_end) begin
      base_q <= base_q + istride_q;
      rows_q <= rows_q - 16'd1;
    end

    // Address handshake: remember the burst.
    if ((m_axi_arvalid && m_axi_arready) || (m_axi_awvalid && m_axi_awready)) begin
      beats_q <= blen;
      baddr_q <= {waddr_q, 3'b000};
      rerr_q  <= 1'b0;
    end

    // One data beat.
    if (rbeat || wbeat) begin
      waddr_q <= waddr_q + 29'd1;
      left_q  <= left_q - LEFT_W'(1);
      beats_q <= beats_q - 5'd1;
      first_q <= 1'b0;
    end
    if (wbeat) widx_q <= widx_q + WIDX_W'(1);
    if (rbeat) begin
      prev_q <= m_axi_rdata;
      if (mw_en) widx_q <= widx_q + WIDX_W'(1);
      if (m_axi_rresp[1] && !rerr_q) begin
        rerr_q  <= 1'b1;
        rcode_q <= m_axi_rresp;
      end
    end
    if (state_q == DMA_FETCH) prev_q <= mr_data;

    // Row setup overrides the beat updates of the last beat.
    if (row_load) begin
      ext_q   <= row_ext;
      waddr_q <= row_ext[31:3];
      ofs_q   <= row_ext[2:0];
      left_q  <= LEFT_W'(row_nw) + LEFT_W'(row_ext[2:0] != 3'd0);
      widx_q  <= '0;
      first_q <= 1'b1;
    end
  end

  // Internal write: a row word is complete once both halves have arrived (DMA-006).
  assign mw_en   = rbeat && !(first_q && (ofs_q != 3'd0));
  assign mw_code = code_q;
  assign mw_addr = base_q + 13'(widx_q);
  assign mw_data = (ofs_q == 3'd0) ? m_axi_rdata
                                   : 64'({m_axi_rdata, prev_q} >> {ofs_q, 3'b000});

  // Internal read of the next row word; the tail beat needs none.
  assign mr_en   = (state_q == DMA_FETCH) && (widx_q < nw_q);
  assign mr_code = code_q;
  assign mr_addr = base_q + 13'(widx_q);

  // Read address and data channels.
  assign m_axi_arvalid = (state_q == DMA_AR);
  assign m_axi_araddr  = {waddr_q, 3'b000};
  assign m_axi_arlen   = 8'(blen - 5'd1);
  assign m_axi_arsize  = 3'd3;
  assign m_axi_arburst = 2'b01;
  assign m_axi_rready  = (state_q == DMA_R) && !mw_stall;

  // Write channels. The strobes mask the bytes outside the row (DMA-005).
  assign m_axi_awvalid = (state_q == DMA_AW);
  assign m_axi_awaddr  = {waddr_q, 3'b000};
  assign m_axi_awlen   = 8'(blen - 5'd1);
  assign m_axi_awsize  = 3'd3;
  assign m_axi_awburst = 2'b01;
  assign m_axi_wvalid  = (state_q == DMA_W);
  assign m_axi_wlast   = (beats_q == 5'd1);
  assign m_axi_wdata   = (ofs_q == 3'd0)
                         ? mr_data
                         : 64'({mr_data, prev_q} >> {4'd8 - 4'(ofs_q), 3'b000});
  always_comb begin
    m_axi_wstrb = 8'hFF;
    if (first_q)                                    m_axi_wstrb = 8'hFF << ofs_q;
    if ((left_q == LEFT_W'(1)) && (ofs_q != 3'd0))  m_axi_wstrb = 8'hFF >> (4'd8 - 4'(ofs_q));
  end
  assign m_axi_bready  = (state_q == DMA_B);

endmodule
