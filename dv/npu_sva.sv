// Purpose: Assert black-box AXI, AXI4-Lite, status and reset obligations.
// Ports/Parameters: Inputs mirror npu_top pin names and widths in SPEC section 3.
// Operation: Sample preponed at posedge. Retain only pin-derived history.
//            REPORT is called after the final sampled transaction by tb_top.
`timescale 1ns / 1ps

module npu_sva #(
    parameter int ARR = 8,
    parameter int PAR = 8,
    parameter bit COUNT_ONLY = 1'b0
) (
    input logic clk,
    input logic rst_n,
    input logic s_axil_awvalid,
    input logic s_axil_awready,
    input logic [7:0] s_axil_awaddr,
    input logic s_axil_wvalid,
    input logic s_axil_wready,
    input logic [31:0] s_axil_wdata,
    input logic [3:0] s_axil_wstrb,
    input logic s_axil_bvalid,
    input logic s_axil_bready,
    input logic [1:0] s_axil_bresp,
    input logic s_axil_arvalid,
    input logic s_axil_arready,
    input logic [7:0] s_axil_araddr,
    input logic s_axil_rvalid,
    input logic s_axil_rready,
    input logic [31:0] s_axil_rdata,
    input logic [1:0] s_axil_rresp,
    input logic m_axi_awvalid,
    input logic m_axi_awready,
    input logic [31:0] m_axi_awaddr,
    input logic [7:0] m_axi_awlen,
    input logic [2:0] m_axi_awsize,
    input logic [1:0] m_axi_awburst,
    input logic m_axi_wvalid,
    input logic m_axi_wready,
    input logic [63:0] m_axi_wdata,
    input logic [7:0] m_axi_wstrb,
    input logic m_axi_wlast,
    input logic m_axi_bvalid,
    input logic m_axi_bready,
    input logic [1:0] m_axi_bresp,
    input logic m_axi_arvalid,
    input logic m_axi_arready,
    input logic [31:0] m_axi_araddr,
    input logic [7:0] m_axi_arlen,
    input logic [2:0] m_axi_arsize,
    input logic [1:0] m_axi_arburst,
    input logic m_axi_rvalid,
    input logic m_axi_rready,
    input logic [63:0] m_axi_rdata,
    input logic [1:0] m_axi_rresp,
    input logic m_axi_rlast,
    input logic cu_busy,
    input logic dma_busy,
    input logic err
);

    // Remember completed request and response boundaries across sampled edges.
    logic have_history;
    logic aw_accept, ar_accept, fault_now, clear_now;
    logic read_open, write_open, read_error;
    logic [8:0] write_left, read_left;
    logic [7:0] read_offset;
    logic [2:0] read_status;
    logic [31:0] commands [5];
    logic [31:0] expected_command;
    logic [1:0] expected_write_code;
    logic expected_write_check;
    int attempts [1:18];
    int adjacent_dma, fence_retires;
    int failures [1:18];
    string test_id, cfg;
    int seed, cycle;

    // Decode basic events from the sampled interface.
    assign aw_accept = s_axil_awvalid && s_axil_awready && s_axil_wvalid && s_axil_wready;
    assign ar_accept = s_axil_arvalid && s_axil_arready;
    assign clear_now = aw_accept && s_axil_awaddr == 8'h04 &&
                       s_axil_wstrb == 4'hf && s_axil_wdata[0];
    assign fault_now = (m_axi_rvalid && m_axi_rready && m_axi_rlast && (read_error || m_axi_rresp[1])) ||
                       (m_axi_bvalid && m_axi_bready && m_axi_bresp[1]);

    // Reconstruct compute and FENCE order from acknowledged PUSH and port history.
    // A DMA may finish after its last response. A following DMA address resolves
    // that transition when dma_busy stays asserted across both commands.
    typedef struct packed {
        int burst_count;
        int cycle_bound;
    } dma_shape_t;
    int compute_fifo[$];
    dma_shape_t dma_fifo[$];
    int dma_age, dma_bound, next_dma_bound;
    bit ideal_dma_so_far, ideal_dma_sample, can_check_dma_bound;
    int compute_left, dma_left;
    bit tail_pending;
    logic retired_dma_prior, done_observable;
    logic [31:0] expected_done;
    logic [127:0] push_snapshot;
    logic prior_push, prior_fault;
    logic predict_cu_busy, predict_dma_busy, predict_fence;
    bit predict_compute_issue, predict_dma_issue, compute_retiring;
    int compute_level_sample, dma_level_sample;
    logic compare_dma_level, dma_level_delayed;
    logic [4:0] compute_level_delayed, dma_level_value;

    // Calculate T from the command snapshot independently of the Python vectors.
    function automatic int compute_cycles(
        input logic [31:0] c0,
        input logic [31:0] c1,
        input logic [31:0] c2
    );
        int size, rows, kt, nt, valid_keys, value;
        size = int'(c0[10:4]);
        case (c0[3:0])
            4'd3: begin
                kt = (int'(c1[31:16]) + ARR - 1) / ARR;
                nt = (int'(c2[15:0]) + ARR - 1) / ARR;
                value = ARR + 1;
                for (int start = 0; start < int'(c1[15:0]); start += 16) begin
                    rows = int'(c1[15:0]) - start;
                    if (rows > 16) rows = 16;
                    value += nt * (kt * (1 + rows + 2 * ARR) + rows + 3);
                end
                return value;
            end
            4'd4: return size * (int'(c1[2:0]) * (1 + 64 / PAR) + 2);
            4'd5: begin
                value = 0;
                for (int row_index = 0; row_index < size; ++row_index) begin
                    valid_keys = c0[11] ? row_index + 1 : size;
                    value += 40 + 4 * ((valid_keys + PAR - 1) / PAR);
                end
                return value;
            end
            4'd6: return 3 * size;
            4'd7: return 62 * size;
            4'd8: return 4 * size;
            default: return 0;
        endcase
    endfunction

    // Count expected burst terminations per DMA command, using 64-bit addresses
    // for the legal case whose exclusive end address is exactly 2^32.
    function automatic dma_shape_t dma_shape(input logic [127:0] command);
        longint unsigned first, cursor, limit, next_page;
        int record_bytes, row_bytes, count, total_beats;
        dma_shape_t result;
        case (command[6:4])
            3'd0, 3'd1, 3'd3: record_bytes = ARR;
            3'd2: record_bytes = 16;
            3'd4, 3'd5: record_bytes = 64;
            default: record_bytes = 8;
        endcase
        row_bytes = int'(command[111:96]) * record_bytes;
        count = 0;
        total_beats = 0;
        for (int row_index = 0; row_index < int'(command[127:112]); ++row_index) begin
            first = longint'(unsigned'(command[63:32])) + longint'(row_index) *
                    longint'(unsigned'(command[95:64]));
            limit = first + longint'(row_bytes);
            cursor = first & ~64'd7;
            total_beats += int'((limit - cursor + 64'd7) / 64'd8);
            while (cursor < limit) begin
                next_page = (cursor & ~64'd4095) + 64'd4096;
                cursor = (cursor + 64'd128 < next_page) ? cursor + 64'd128 : next_page;
                count++;
            end
        end
        result.burst_count = count;
        result.cycle_bound = 2 * total_beats + 8 * count + 4 * int'(command[127:112]) + 16;
        return result;
    endfunction

    // Snapshot prior host events and expected queue levels. Delayed BVALID
    // confirms admission without assuming a result for a rejected PUSH.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prior_push <= 1'b0;
            prior_fault <= 1'b0;
            push_snapshot <= '0;
            compute_level_delayed <= '0;
            dma_level_delayed <= 1'b0;
            dma_level_value <= '0;
        end else begin
            prior_push <= aw_accept && s_axil_wstrb == 4'hf && s_axil_awaddr == 8'h34;
            prior_fault <= fault_now;
            if (aw_accept && s_axil_awaddr == 8'h34)
                push_snapshot <= {commands[3], commands[2], commands[1], commands[0]};
            if (ar_accept) begin
                compute_level_delayed <= 5'(compute_level_sample);
                dma_level_value <= 5'(dma_level_sample);
                dma_level_delayed <= compare_dma_level;
            end
        end
    end

    // Derive current-cycle eligibility after the half-cycle driver settles.
    // Scalar predictions are stable before the SVA samples at the rising edge.
    always @(negedge clk) begin
        #3;
        predict_compute_issue = 1'b0;
        predict_dma_issue = 1'b0;
        predict_fence = 1'b0;
        retired_dma_prior = 1'b0;
        if (!rst_n || prior_fault) begin
            compute_fifo.delete();
            dma_fifo.delete();
            dma_left = 0;
            tail_pending = 1'b0;
        end
        if (rst_n && !prior_fault) begin
            if (prior_push && s_axil_bvalid && s_axil_bresp == 2'b00) begin
                case (push_snapshot[3:0])
                    4'd0: begin
                        compute_fifo.push_back(-1);
                        dma_fifo.push_back({32'hffffffff, 32'b0});
                    end
                    4'd1, 4'd2: dma_fifo.push_back(dma_shape(push_snapshot));
                    default: compute_fifo.push_back(compute_cycles(push_snapshot[31:0], push_snapshot[63:32],
                                                                    push_snapshot[95:64]) + 2);
                endcase
            end
            if (tail_pending && !dma_busy) begin
                retired_dma_prior = 1'b1;
                tail_pending = 1'b0;
            end
            if (compute_fifo.size() != 0 && compute_left == 0 && compute_fifo[0] >= 0)
                predict_compute_issue = 1'b1;
            if (dma_fifo.size() != 0 && dma_fifo[0].burst_count >= 0 && dma_left == 0 &&
                (!tail_pending || m_axi_arvalid || m_axi_awvalid))
                predict_dma_issue = 1'b1;
            if (predict_dma_issue && tail_pending)
                retired_dma_prior = 1'b1;
            if (compute_fifo.size() != 0 && dma_fifo.size() != 0 &&
                compute_fifo[0] == -1 && dma_fifo[0].burst_count == -1 && compute_left == 0 &&
                dma_left == 0 && !tail_pending)
                predict_fence = 1'b1;
        end
        compute_level_sample = compute_fifo.size();
        dma_level_sample = dma_fifo.size();
        compare_dma_level = !tail_pending;
        compute_retiring = compute_left == 1;
        done_observable = !tail_pending || retired_dma_prior;
        predict_cu_busy = compute_left > 0 || predict_compute_issue;
        predict_dma_busy = dma_left > 0 || predict_dma_issue;
        next_dma_bound = predict_dma_issue ? dma_fifo[0].cycle_bound : 0;
        ideal_dma_sample = !cu_busy && m_axi_arready && m_axi_awready && m_axi_wready &&
                           (!read_open || m_axi_rvalid) &&
                           (!(write_open && write_left == 0) || m_axi_bvalid);
        can_check_dma_bound = !tail_pending || dma_fifo.size() == 0 ||
                              dma_fifo[0].burst_count == -1;
    end

    // Retire separately so a compute and DMA completing at one edge count twice.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            expected_done <= '0;
        else
            expected_done <= expected_done + 32'(retired_dma_prior) +
                             32'(predict_fence) + 32'(compute_retiring);
    end

    // Advance reference state at the exact edge that ends each sampled cycle.
    always @(posedge clk) begin
        dma_shape_t issued;
        if (!rst_n) begin
            compute_left = 0;
            dma_left = 0;
            tail_pending = 1'b0;
            dma_age = 0;
            dma_bound = 0;
            ideal_dma_so_far = 1'b0;
        end else begin
            if (predict_fence) begin
                void'(compute_fifo.pop_front());
                void'(dma_fifo.pop_front());
            end
            if (predict_compute_issue)
                compute_left = compute_fifo.pop_front();
            if (compute_left > 0)
                compute_left--;
            if (predict_dma_issue) begin
                issued = dma_fifo.pop_front();
                dma_left = issued.burst_count;
                tail_pending = 1'b0;
                dma_age = 1;
                dma_bound = next_dma_bound;
                ideal_dma_so_far = ideal_dma_sample;
            end else if (dma_busy) begin
                dma_age++;
                ideal_dma_so_far &= ideal_dma_sample;
            end else begin
                dma_age = 0;
                dma_bound = 0;
                ideal_dma_so_far = 1'b0;
            end
            if (dma_left > 0 && ((m_axi_rvalid && m_axi_rready && m_axi_rlast) ||
                                (m_axi_bvalid && m_axi_bready))) begin
                dma_left--;
                if (dma_left == 0)
                    tail_pending = 1'b1;
            end
        end
    end
    // Predict reject and bus-error registers using the pre-edge command image.
    logic expected_error;
    logic [2:0] error_fields;
    logic [31:0] error_address, last_ar_address, last_aw_address;
    logic [1:0] first_read_error_code, last_reject;
    logic reject_known;
    logic [31:0] status_snapshot, error_address_snapshot, done_snapshot;
    logic [1:0] reject_snapshot;
    logic reject_snapshot_known, done_snapshot_known;

    // Reject malformed commands before inspecting queue capacity (SPEC 9.1).
    function automatic bit invalid_push(
        input logic [31:0] c0,
        input logic [31:0] c1,
        input logic [31:0] c2,
        input logic [31:0] c3,
        input logic [31:0] c4
    );
        logic [3:0] opcode;
        int memory_code, record_bytes, record_count, row_count, row_records, kb;
        longint unsigned end_record, end_address;
        opcode = c0[3:0];
        if (opcode == 4'd0)
            return 1'b0;
        if (opcode inside {4'd1, 4'd2}) begin
            memory_code = int'(c0[6:4]);
            case (memory_code)
                0: begin record_bytes = ARR; record_count = 64 * (784 / ARR); end
                1: begin record_bytes = ARR; record_count = 784 * (64 / ARR); end
                2: begin record_bytes = 16; record_count = 64; end
                3: begin record_bytes = ARR; record_count = 64 * (64 / ARR); end
                4, 5: begin record_bytes = 64; record_count = 1024; end
                6: begin record_bytes = 8; record_count = 1024; end
                default: begin record_bytes = 8; record_count = 64; end
            endcase
            if ((opcode == 4'd1 && memory_code inside {3, 7}) ||
                (opcode == 4'd2 && !(memory_code inside {3, 4, 7})))
                return 1'b1;
            row_count = int'(c3[31:16]);
            row_records = int'(c3[15:0]);
            if (row_count == 0 || row_records == 0)
                return 1'b1;
            end_record = longint'(c0[31:16]) + (longint'(row_count) - 64'd1) * longint'(c4[15:0]) +
                         longint'(row_records);
            end_address = longint'(unsigned'(c1)) + (longint'(row_count) - 64'd1) * longint'(unsigned'(c2)) +
                          longint'(row_records * record_bytes);
            return end_record > longint'(record_count) || end_address > 64'h1_0000_0000;
        end
        if (opcode == 4'd3)
            return c1[15:0] < 16'd1 || c1[15:0] > 16'd64 ||
                   c1[31:16] < 16'd1 || c1[31:16] > 16'd784 ||
                   c2[15:0] < 16'd1 || c2[15:0] > 16'd64;
        if (opcode > 4'd8 || c0[10:4] < 7'd1 || c0[10:4] > 7'd64)
            return 1'b1;
        if (opcode == 4'd4) begin
            kb = int'(c1[2:0]);
            return kb < 1 || kb > 4 || int'(c0[15:12]) + kb > 16 || int'(c0[31:28]) + kb > 16;
        end
        if (opcode == 4'd5)
            return c0[27:24] == c0[19:16] || c0[27:24] == c0[23:20];
        return 1'b0;
    endfunction

    // Track observable error metadata and the exact architectural read snapshots.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_error <= 1'b0;
            error_fields <= '0;
            error_address <= '0;
            last_ar_address <= '0;
            last_aw_address <= '0;
            first_read_error_code <= '0;
            status_snapshot <= '0;
            error_address_snapshot <= '0;
            reject_snapshot <= '0;
            reject_snapshot_known <= 1'b1;
            done_snapshot <= '0;
            done_snapshot_known <= 1'b1;
        end else begin
            if (m_axi_arvalid && m_axi_arready)
                last_ar_address <= m_axi_araddr;
            if (m_axi_awvalid && m_axi_awready)
                last_aw_address <= m_axi_awaddr;
            if (m_axi_rvalid && m_axi_rready && m_axi_rresp[1] && !read_error)
                first_read_error_code <= m_axi_rresp;
            if (fault_now) begin
                expected_error <= 1'b1;
                if (m_axi_bvalid && m_axi_bready && m_axi_bresp[1]) begin
                    error_fields <= {1'b1, m_axi_bresp};
                    error_address <= last_aw_address;
                end else begin
                    error_fields <= {1'b0, (read_error ? first_read_error_code : m_axi_rresp)};
                    error_address <= last_ar_address;
                end
            end else if (clear_now) begin
                expected_error <= 1'b0;
                error_fields <= '0;
                error_address <= '0;
            end
            if (ar_accept) begin
                status_snapshot <= {25'b0, error_fields, dma_busy, cu_busy, expected_error,
                                    (!cu_busy && !dma_busy && compute_level_sample == 0 && dma_level_sample == 0)};
                error_address_snapshot <= error_address;
                reject_snapshot <= last_reject;
                reject_snapshot_known <= reject_known;
                done_snapshot <= expected_done + 32'(retired_dma_prior);
                done_snapshot_known <= done_observable;
            end
        end
    end
    // Reserved and unaligned host offsets are illegal for the corresponding access.
    function automatic bit writable(input logic [7:0] address);
        return address inside {8'h04, 8'h20, 8'h24, 8'h28, 8'h2c, 8'h30, 8'h34};
    endfunction

    function automatic bit readable(input logic [7:0] address);
        return address inside {8'h00, 8'h08, 8'h0c, 8'h10, 8'h14, 8'h18,
                               8'h20, 8'h24, 8'h28, 8'h2c, 8'h30};
    endfunction

    // Strobe-free lanes do not participate in WDATA knownness.
    function automatic bit known_write(
        input logic [63:0] data,
        input logic [7:0] mask
    );
        for (int lane = 0; lane < 8; ++lane) begin
            if (mask[lane] === 1'b1 && $isunknown(data[8 * lane +: 8]))
                return 1'b0;
        end
        return !$isunknown(mask);
    endfunction

    // Hold the write response oracle and CSR snapshots across response stalls.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            have_history <= 1'b0;
            read_open <= 1'b0;
            write_open <= 1'b0;
            read_error <= 1'b0;
            write_left <= '0;
            read_left <= '0;
            read_offset <= '0;
            read_status <= '0;
            expected_command <= '0;
            expected_write_code <= '0;
            expected_write_check <= 1'b0;
            last_reject <= '0;
            reject_known <= 1'b1;
            foreach (commands[index])
                commands[index] <= '0;
        end else begin
            have_history <= 1'b1;
            if (ar_accept) begin
                read_offset <= s_axil_araddr;
                read_status <= {dma_busy, cu_busy, err};
                if (s_axil_araddr inside {8'h20, 8'h24, 8'h28, 8'h2c, 8'h30})
                    expected_command <= commands[(int'(s_axil_araddr) - 32) / 4];
            end
            if (aw_accept) begin
                logic [1:0] reject_code;
                bit uncertain;
                expected_write_check <= s_axil_awaddr != 8'h34 || s_axil_wstrb != 4'hf;
                expected_write_code <= writable(s_axil_awaddr) && s_axil_wstrb == 4'hf ? 2'b00 : 2'b10;
                if (s_axil_awaddr == 8'h34 && s_axil_wstrb == 4'hf) begin
                    reject_code = 2'd0;
                    uncertain = 1'b0;
                    if (expected_error)
                        reject_code = 2'd1;
                    else if (invalid_push(commands[0], commands[1], commands[2], commands[3], commands[4]))
                        reject_code = 2'd2;
                    else if ((commands[0][3:0] == 4'd0 || commands[0][3:0] >= 4'd3) &&
                             compute_level_sample == 16)
                        reject_code = 2'd3;
                    else if (commands[0][3:0] <= 4'd2 && dma_level_sample >= 16) begin
                        if (compare_dma_level)
                            reject_code = 2'd3;
                        else
                            uncertain = 1'b1;
                    end
                    if (fault_now && !expected_error && reject_code != 0)
                        uncertain = 1'b1;
                    expected_write_code <= reject_code == 0 ? 2'b00 : 2'b10;
                    expected_write_check <= !uncertain;
                    if (uncertain)
                        reject_known <= 1'b0;
                    else if (reject_code != 0) begin
                        last_reject <= reject_code;
                        reject_known <= 1'b1;
                    end
                end
                if (s_axil_wstrb == 4'hf && s_axil_awaddr inside {8'h20, 8'h24, 8'h28, 8'h2c, 8'h30})
                    commands[(int'(s_axil_awaddr) - 32) / 4] <= s_axil_wdata;
            end
            if (m_axi_arvalid && m_axi_arready) begin
                read_open <= 1'b1;
                read_left <= {1'b0, m_axi_arlen} + 9'd1;
                read_error <= 1'b0;
            end
            if (m_axi_rvalid && m_axi_rready) begin
                read_left <= read_left - 9'd1;
                read_error <= read_error || m_axi_rresp[1];
                if (m_axi_rlast)
                    read_open <= 1'b0;
            end
            if (m_axi_awvalid && m_axi_awready) begin
                write_open <= 1'b1;
                write_left <= {1'b0, m_axi_awlen} + 9'd1;
            end
            if (m_axi_wvalid && m_axi_wready)
                write_left <= write_left - 9'd1;
            if (m_axi_bvalid && m_axi_bready)
                write_open <= 1'b0;
        end
    end

    // Check read payload against the sampled register and access class.
    function automatic bit correct_read(
        input logic [7:0] offset,
        input logic [31:0] data,
        input logic [1:0] response,
        input logic [31:0] command
    );
        if (!readable(offset))
            return {response, data} === {2'b10, 32'b0};
        if (response !== 2'b00)
            return 1'b0;
        case (offset)
            8'h00: return data === 32'h4e505531;
            8'h08: return data[31:7] === '0;
            8'h10: return data[31:2] === '0;
            8'h14: return (data & ~32'h00001f1f) === '0 &&
                          data[4:0] <= 5'd16 && data[12:8] <= 5'd16;
            8'h20, 8'h24, 8'h28, 8'h2c, 8'h30: return data === command;
            default: return 1'b1;
        endcase
    endfunction

    // Print one diagnostic per sampled violation. The corrupted instance only counts.
    task automatic fail(input int id, input string spec_section, input string expected, input string observed);
        failures[id]++;
        if (!COUNT_ONLY)
            $display("[FAIL] test=%s seed=%0d cfg=%s index=A%02d cycle=%0d spec=%s expected=%s observed=%s",
                     test_id, seed, cfg, id, cycle, spec_section, expected, observed);
    endtask

    // Report non-vacuous attempts for active properties and the total violations.
    task automatic report(output int total);
        total = 0;
        if (!COUNT_ONLY) begin
            $display("[INFO] COVER group=G03.paired_fence count=%0d", fence_retires);
            $display("[INFO] COVER group=G04.dma_next_issue count=%0d", adjacent_dma);
        end
        for (int id = 1; id <= 18; ++id) begin
            $display("[INFO] SVA copy=%0d id=A%02d attempts=%0d pass=%0d fail=%0d",
                     COUNT_ONLY, id, attempts[id], attempts[id] - failures[id], failures[id]);
            total += failures[id];
        end
    endtask

    // Initial configuration is diagnostic metadata, never an assertion assumption.
    initial begin
        void'($value$plusargs("TEST=%s", test_id));
        void'($value$plusargs("CFG=%s", cfg));
        void'($value$plusargs("SEED=%d", seed));
        cycle = -1;
        adjacent_dma = 0;
        fence_retires = 0;
        foreach (attempts[id]) begin
            attempts[id] = 0;
            failures[id] = 0;
        end
    end

    // Count completed, enabled samples independently of simulator vacuity reporting.
    logic previously_stalled_host, previously_stalled_axi;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            previously_stalled_host <= 1'b0;
            previously_stalled_axi <= 1'b0;
        end else begin
            previously_stalled_host <= (s_axil_bvalid && !s_axil_bready) || (s_axil_rvalid && !s_axil_rready);
            previously_stalled_axi <= (m_axi_arvalid && !m_axi_arready) ||
                                      (m_axi_awvalid && !m_axi_awready) || (m_axi_wvalid && !m_axi_wready) ||
                                      (m_axi_rvalid && !m_axi_rready) || (m_axi_bvalid && !m_axi_bready);
        end
    end

    // Count antecedents explicitly so an unexercised class remains visible.
    always @(posedge clk) begin
        cycle++;
        if (rst_n) begin
            attempts[1]++;
            attempts[3]++;
            attempts[9] += int'(m_axi_arvalid || m_axi_awvalid || m_axi_rvalid || m_axi_bvalid);
            attempts[10] += int'(m_axi_wvalid);
            attempts[12]++;
            attempts[13] += int'(predict_fence);
            if (predict_fence)
                fence_retires++;
            if (predict_dma_issue && retired_dma_prior && dma_busy)
                adjacent_dma++;
            attempts[14] += int'(dma_busy || predict_dma_busy || m_axi_arvalid || m_axi_awvalid ||
                                 m_axi_wvalid || read_open || write_open);
            attempts[15]++;
            if (have_history) begin
                attempts[2]++;
                attempts[4]++;

            end
            attempts[5] += int'(previously_stalled_host);
            attempts[6] += int'(s_axil_rvalid || (s_axil_bvalid && expected_write_check));
            attempts[7] += int'(previously_stalled_axi);
            attempts[8] += int'(m_axi_arvalid || m_axi_awvalid);
            attempts[11] += int'(s_axil_rvalid && read_offset == 8'h08);
            attempts[16]++;
        end else begin
            attempts[17]++;
            attempts[18]++;
        end
    end

    // AXI4-Lite acceptance and response lifecycle.
    A01: assert property (@(posedge clk) disable iff (!rst_n)
        {s_axil_awready, s_axil_wready} === {2{(s_axil_awvalid && s_axil_wvalid && !s_axil_bvalid)}})
        else fail(1, "8.2", "joint AW/W readiness", $sformatf("%b%b", s_axil_awready, s_axil_wready));
    A02: assert property (@(posedge clk) disable iff (!rst_n)
        have_history |-> s_axil_bvalid === $past(aw_accept || (s_axil_bvalid && !s_axil_bready)))
        else fail(2, "8.2", "BVALID follows acceptance/stall", $sformatf("BVALID=%b", s_axil_bvalid));
    A03: assert property (@(posedge clk) disable iff (!rst_n)
        s_axil_arready === (s_axil_arvalid && !s_axil_rvalid))
        else fail(3, "8.2", "AR readiness equation", $sformatf("ARREADY=%b", s_axil_arready));
    A04: assert property (@(posedge clk) disable iff (!rst_n)
        have_history |-> s_axil_rvalid === $past(ar_accept || (s_axil_rvalid && !s_axil_rready)))
        else fail(4, "8.2", "RVALID follows acceptance/stall", $sformatf("RVALID=%b", s_axil_rvalid));

    A05: assert property (@(posedge clk) disable iff (!rst_n)
        previously_stalled_host |->
        ((!$past(s_axil_bvalid && !s_axil_bready) || $stable(s_axil_bresp)) &&
         (!$past(s_axil_rvalid && !s_axil_rready) || $stable({s_axil_rresp, s_axil_rdata}))))
        else fail(5, "8.2", "stable B/R payload", $sformatf("BRESP=%h RRESP=%h RDATA=%h",
                                                          s_axil_bresp, s_axil_rresp, s_axil_rdata));

    A06: assert property (@(posedge clk) disable iff (!rst_n)
        ((s_axil_bvalid && expected_write_check) || s_axil_rvalid) |->
        ((!(s_axil_bvalid && expected_write_check) || s_axil_bresp === expected_write_code) &&
         (!s_axil_rvalid ||
          (correct_read(read_offset, s_axil_rdata, s_axil_rresp, expected_command) &&
           (read_offset != 8'h08 || s_axil_rdata === status_snapshot) &&
           (read_offset != 8'h0c || s_axil_rdata === error_address_snapshot) &&
           (read_offset != 8'h10 || !reject_snapshot_known || s_axil_rdata[1:0] === reject_snapshot) &&
           (read_offset != 8'h18 || !done_snapshot_known || s_axil_rdata === done_snapshot)))))
        else fail(6, "4/8/9", "access response and port-derived CSR snapshot",
                  $sformatf("BRESP=%h AR=%h RRESP=%h DATA=%h", s_axil_bresp, read_offset,
                            s_axil_rresp, s_axil_rdata));

    // AXI payload stability applies through the completing handshake.
    A07: assert property (@(posedge clk) disable iff (!rst_n)
        previously_stalled_axi |->
        ((!$past(m_axi_arvalid && !m_axi_arready) || (m_axi_arvalid &&
           $stable({m_axi_araddr, m_axi_arlen, m_axi_arsize, m_axi_arburst}))) &&
         (!$past(m_axi_awvalid && !m_axi_awready) || (m_axi_awvalid &&
           $stable({m_axi_awaddr, m_axi_awlen, m_axi_awsize, m_axi_awburst}))) &&
         (!$past(m_axi_wvalid && !m_axi_wready) || (m_axi_wvalid &&
           $stable({m_axi_wdata, m_axi_wstrb, m_axi_wlast}))) &&
         (!$past(m_axi_rvalid && !m_axi_rready) || (m_axi_rvalid &&
           $stable({m_axi_rdata, m_axi_rresp, m_axi_rlast}))) &&
         (!$past(m_axi_bvalid && !m_axi_bready) || (m_axi_bvalid && $stable(m_axi_bresp)))))
        else fail(7, "6.3", "stable AXI payload under stall",
                  $sformatf("valid AR/AW/W/R/B=%b%b%b%b%b", m_axi_arvalid, m_axi_awvalid,
                            m_axi_wvalid, m_axi_rvalid, m_axi_bvalid));

    // The burst must start and end inside one 4 KB AXI address page.
    function automatic bit legal_burst(
        input logic [2:0] size,
        input logic [1:0] burst_kind,
        input logic [11:0] page_offset,
        input logic [7:0] beats_minus_one
    );
        return {size, burst_kind, page_offset[2:0]} === {3'd3, 2'b01, 3'b000} &&
               beats_minus_one < 8'd16 && int'(page_offset) + 8 * (int'(beats_minus_one) + 1) <= 4096;
    endfunction

    A08: assert property (@(posedge clk) disable iff (!rst_n)
        (m_axi_arvalid || m_axi_awvalid) |->
        ((!m_axi_arvalid || legal_burst(m_axi_arsize, m_axi_arburst, m_axi_araddr[11:0], m_axi_arlen)) &&
         (!m_axi_awvalid || legal_burst(m_axi_awsize, m_axi_awburst, m_axi_awaddr[11:0], m_axi_awlen))))
        else fail(8, "6.3", "aligned 8-byte INCR within 4KB",
                  $sformatf("AR=%h AW=%h", m_axi_araddr, m_axi_awaddr));
    A09: assert property (@(posedge clk) disable iff (!rst_n)
        (m_axi_arvalid || m_axi_awvalid || m_axi_rvalid || m_axi_bvalid) |->
        !(m_axi_arvalid && m_axi_awvalid) &&
        (!(m_axi_arvalid || m_axi_awvalid) || (!read_open && !write_open)) &&
        (!(m_axi_rvalid && m_axi_rready) || (read_open && m_axi_rlast === (read_left == 9'd1))) &&
        (!(m_axi_bvalid && m_axi_bready) || (write_open && write_left == 9'd0)))
        else fail(9, "6.3", "one outstanding burst and ordered responses",
                  $sformatf("AR=%b AW=%b Ropen=%b Wopen=%b", m_axi_arvalid, m_axi_awvalid, read_open, write_open));
    A10: assert property (@(posedge clk) disable iff (!rst_n)
        m_axi_wvalid |-> write_open && write_left != 9'd0 && m_axi_wlast === (write_left == 9'd1))
        else fail(10, "6.3", "AW before W and WLAST only on last beat",
                  $sformatf("open=%b left=%0d WLAST=%b", write_open, write_left, m_axi_wlast));

    // Status snapshots, DMA activity, error propagation and reset behavior.
    A11: assert property (@(posedge clk) disable iff (!rst_n)
        s_axil_rvalid && read_offset == 8'h08 |-> s_axil_rdata[3:1] === read_status)
        else fail(11, "4", "status reflects sampled pins", $sformatf("STATUS=%h", s_axil_rdata));
    A12: assert property (@(posedge clk) disable iff (!rst_n)
        cu_busy === predict_cu_busy &&
        (!(s_axil_rvalid && read_offset == 8'h14) ||
         (s_axil_rdata[12:8] === compute_level_delayed &&
          (!dma_level_delayed || s_axil_rdata[4:0] === dma_level_value))))
        else fail(12, "8.3", $sformatf("cu_busy=%b compute level=%0d", predict_cu_busy, compute_level_delayed),
                  $sformatf("cu_busy=%b queue data=%h", cu_busy, s_axil_rdata));
    A13: assert property (@(posedge clk) disable iff (!rst_n)
        predict_fence |-> {cu_busy, dma_busy} === 2'b00)
        else fail(13, "8.3 TIM-013", "both engines idle for FENCE", $sformatf("busy=%b%b", cu_busy, dma_busy));
    A14: assert property (@(posedge clk) disable iff (!rst_n)
        (dma_busy || predict_dma_busy || m_axi_arvalid || m_axi_awvalid ||
         m_axi_wvalid || read_open || write_open) |->
        dma_busy && (predict_dma_issue || dma_age < 2_000_000) &&
        (predict_dma_issue || !can_check_dma_bound || !ideal_dma_so_far ||
         !ideal_dma_sample || dma_bound == 0 || dma_age < dma_bound))
        else fail(14, "8.4", "DMA busy through transfer and within applicable bound",
                  $sformatf("dma_busy=%b age=%0d bound=%0d", dma_busy, dma_age, dma_bound));
    A15: assert property (@(posedge clk) disable iff (!rst_n)
        !$isunknown({cu_busy, dma_busy, err, s_axil_awready, s_axil_wready, s_axil_bvalid,
                     s_axil_arready, s_axil_rvalid, m_axi_awvalid, m_axi_wvalid, m_axi_arvalid,
                     m_axi_bready, m_axi_rready}) &&
        (!s_axil_bvalid || !$isunknown(s_axil_bresp)) &&
        (!s_axil_rvalid || !$isunknown({s_axil_rresp, s_axil_rdata})) &&
        (!m_axi_awvalid || !$isunknown({m_axi_awaddr, m_axi_awlen, m_axi_awsize, m_axi_awburst})) &&
        (!m_axi_arvalid || !$isunknown({m_axi_araddr, m_axi_arlen, m_axi_arsize, m_axi_arburst})) &&
        (!m_axi_wvalid || (!$isunknown(m_axi_wlast) && known_write(m_axi_wdata, m_axi_wstrb))))
        else fail(15, "3", "known visible controls and valid payload", "X/Z detected");
    A16: assert property (@(posedge clk) disable iff (!rst_n)
        err === expected_error && (!prior_fault || (err && !dma_busy)))
        else fail(16, "9.2", $sformatf("latched err=%b, stop DMA at e+1", expected_error),
                  $sformatf("err=%b DMA busy=%b", err, dma_busy));
    A17: assert property (@(posedge clk)
        !rst_n |-> {s_axil_awready, s_axil_arready, s_axil_wready, s_axil_bvalid, s_axil_rvalid,
                    m_axi_awvalid, m_axi_arvalid, m_axi_wvalid, m_axi_bready, m_axi_rready,
                    cu_busy, dma_busy, err} === '0)
        else fail(17, "9.3", "control outputs zero during reset", "active or unknown control");
    A18: assert property (@(posedge clk)
        !rst_n |-> {m_axi_awready, m_axi_arready, m_axi_wready, m_axi_bvalid, m_axi_rvalid} === '0)
        else fail(18, "9.3", "AXI responder reset with DUT", "active or unknown responder");

endmodule
