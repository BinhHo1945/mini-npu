// =============================================================================
// Purpose   : Shared constants and types of the NPU: command words, opcodes,
//             memory codes, bus response codes and controller states.
// Ports     : none.
// Parameters: none (ARR and PAR are parameters of the modules).
// Operation : A queued command is the five command registers CMD0-CMD4 packed
//             with CMD0 in the low word. Field positions follow spec 6.1.
// =============================================================================
package npu_pkg;

  localparam int CMD_WORDS = 5;                  // CMD0..CMD4
  localparam int CMD_W     = 32 * CMD_WORDS;
  localparam int QDEPTH    = 16;                 // entries per queue
  localparam int LVL_W     = $clog2(QDEPTH) + 1;

  // Fixed systolic array limits (spec 3.1).
  localparam int SA_M_MAX = 64;
  localparam int SA_K_MAX = 784;
  localparam int SA_N_MAX = 64;
  localparam int SA_MB    = 16;                  // rows of an accumulator block

  localparam logic [31:0] ID_VALUE = 32'h4E505531;

  // AXI response codes used by the slave.
  localparam logic [1:0] RESP_OKAY   = 2'b00;
  localparam logic [1:0] RESP_SLVERR = 2'b10;

  // REJECT register values (spec 9.1).
  localparam logic [1:0] REJ_NONE  = 2'd0;
  localparam logic [1:0] REJ_ERR   = 2'd1;
  localparam logic [1:0] REJ_CMD   = 2'd2;
  localparam logic [1:0] REJ_FULL  = 2'd3;

  // Opcodes (CMD0[3:0]).
  typedef enum logic [3:0] {
    OPC_FENCE  = 4'd0,
    OPC_LOAD   = 4'd1,
    OPC_STORE  = 4'd2,
    OPC_GEMM   = 4'd3,
    OPC_LINEAR = 4'd4,
    OPC_ATTN   = 4'd5,
    OPC_ADD    = 4'd6,
    OPC_LN     = 4'd7,
    OPC_GELU   = 4'd8
  } opcode_e;

  // Internal memory codes (spec 5).
  typedef enum logic [2:0] {
    MEM_SA_A  = 3'd0,
    MEM_SA_W  = 3'd1,
    MEM_SA_P  = 3'd2,
    MEM_SA_Y  = 3'd3,
    MEM_VU_T  = 3'd4,
    MEM_VU_W  = 3'd5,
    MEM_VU_P  = 3'd6,
    MEM_VU_ST = 3'd7
  } mem_e;

  // DMA engine states.
  typedef enum logic [2:0] {
    DMA_IDLE,   // waiting for a command
    DMA_AR,     // read address handshake
    DMA_R,      // read data beats
    DMA_AW,     // write address handshake
    DMA_FETCH,  // read the next row word from internal memory
    DMA_W,      // write data beat
    DMA_B       // write response
  } dma_state_e;

  // Systolic array controller states (spec 7.6).
  typedef enum logic [2:0] {
    SA_IDLE,
    SA_LOAD_W,  // first weight tile into the shadow registers
    SA_SWAP,    // shadow to active
    SA_STREAM,  // feed A rows, accumulate, prefetch
    SA_POST     // requantize and write Y
  } sa_state_e;

  // Records of each internal memory (spec 5).
  function automatic logic [15:0] mem_records(input logic [2:0] code, input int arr);
    case (code)
      MEM_SA_A:  mem_records = 16'(SA_M_MAX * (SA_K_MAX / arr));
      MEM_SA_W:  mem_records = 16'(SA_K_MAX * (SA_N_MAX / arr));
      MEM_SA_P:  mem_records = 16'd64;
      MEM_SA_Y:  mem_records = 16'(SA_M_MAX * (SA_N_MAX / arr));
      MEM_VU_ST: mem_records = 16'd64;
      default:   mem_records = 16'd1024;
    endcase
  endfunction

  // log2 of the number of 64-bit words of one record.
  function automatic logic [1:0] mem_wpr_log2(input logic [2:0] code, input int arr);
    case (code)
      MEM_SA_A, MEM_SA_W, MEM_SA_Y: mem_wpr_log2 = 2'($clog2(arr / 8));
      MEM_SA_P:                     mem_wpr_log2 = 2'd1;
      MEM_VU_T, MEM_VU_W:           mem_wpr_log2 = 2'd3;
      default:                      mem_wpr_log2 = 2'd0;
    endcase
  endfunction

endpackage
