`timescale 1ns/1ps
`default_nettype none

// Integrated regression for vibration_top with a simulated PS. Expects in the working directory:
// low.mem, high.mem, and request.hex, response.hex, count.txt from build/vectors/all.
// Parameters LANES/FIFO_DEPTH may be overridden at elaboration. Plusarg: +SEED=<n>.
// Output lines: RESULT (per response), TIMING (per frame of the continuous pass), ACTIVITY, SUMMARY,
// and exactly one "TEST PASSED" or "TEST FAILED" line.
module tb_system;
    parameter int LANES      = 4;
    parameter int FIFO_DEPTH = 4;
    localparam int MAXFR      = 64;
    localparam int WAIT_LIMIT = 500_000;
    localparam real CLOCK_HZ  = 100.0e6;  // assumed clock for throughput conversion only

    localparam int BAD_OPCODE = 1, BAD_LENGTH = 2, HEADER_TLAST = 3, RESERVED_BIT = 4,
                   CHANNEL_ORDER = 5, EARLY_TLAST = 6, MISSING_TLAST = 7;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        s_axis_tvalid = 1'b0;
    logic        s_axis_tready;
    logic [31:0] s_axis_tdata = '0;
    logic        s_axis_tlast = 1'b0;
    logic        m_axis_tvalid;
    logic        m_axis_tready = 1'b0;
    logic [31:0] m_axis_tdata;
    logic        m_axis_tlast;
    logic        protocol_error;
    logic [31:0] seed = 32'd6463;

    always #5 clk = ~clk;

    vibration_top #(.LANES(LANES), .FIFO_DEPTH(FIFO_DEPTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .s_axis_tvalid(s_axis_tvalid), .s_axis_tready(s_axis_tready),
        .s_axis_tdata(s_axis_tdata), .s_axis_tlast(s_axis_tlast),
        .m_axis_tvalid(m_axis_tvalid), .m_axis_tready(m_axis_tready),
        .m_axis_tdata(m_axis_tdata), .m_axis_tlast(m_axis_tlast),
        .protocol_error(protocol_error)
    );

    function automatic logic [31:0] xs32(input logic [31:0] x);
        logic [31:0] y;
        y = x ^ (x << 13);
        y = y ^ (y >> 17);
        return y ^ (y << 5);
    endfunction

    function automatic logic chance(input logic [31:0] r, input logic [7:0] pct);
        return (r[15:0] % 16'd100) < {8'd0, pct};
    endfunction

    logic [32:0] req_mem [0:257*MAXFR-1];
    logic [32:0] rsp_mem [0:10*MAXFR-1];
    int nframes = 0;
    int err_load = 0;
    initial begin : load_vectors
        integer fd, rc;
        fd = $fopen("count.txt", "r");
        if (fd != 0) begin
            rc = $fscanf(fd, "%d", nframes);
            $fclose(fd);
        end
        $readmemh("request.hex", req_mem);
        $readmemh("response.hex", rsp_mem);
        if (nframes < 2 || nframes > MAXFR || req_mem[0][31:24] !== 8'd1 || rsp_mem[9][32] !== 1'b1) begin
            err_load = 1;
            $display("ERROR: vectors missing or malformed (count.txt=%0d)", nframes);
        end
    end

    int cycle = 0;
    always @(posedge clk) cycle <= cycle + 1;

    // PS response sink: random stalls plus optional long stalls.
    logic [7:0]  stall_pct = 8'd0;
    logic        long_stalls = 1'b0;
    logic [31:0] rng_rd = 32'd1;
    int hold = 0;
    always @(posedge clk) begin
        rng_rd        <= rst_n ? xs32(rng_rd) : (xs32(seed ^ 32'h3c3c_7171) | 32'd1);
        m_axis_tready <= (hold == 0) && !chance(rng_rd, stall_pct);
        if (hold != 0) hold <= hold - 1;
        else if (long_stalls && rng_rd[31:24] == 8'h69) hold <= 40;
    end

    // Monitor: response comparison, stability, reset quietness, error flag, timing and activity.
    logic [32:0] exp_words [0:4095];
    int exp_wr = 0;
    int exp_rd = 0;
    int words = 0;
    int responses = 0;
    int headers = 0;
    int frames_in = 0;
    int err_mon = 0;
    int phase = 0;
    int phase_base = 0;
    logic        err_allowed = 1'b0;
    logic        pres_is_header = 1'b0;
    logic        measure = 1'b0;
    logic        stalled_q = 1'b0;
    logic [32:0] stalled_word = '0;
    logic        fir_seen = 1'b0;
    int hdr_cyc [0:MAXFR*4-1];
    int rsp_cyc [0:MAXFR*4-1];
    int last_in_cyc [0:MAXFR*4-1];
    int fir_first_cyc [0:MAXFR*4-1];
    logic [31:0] obs [0:9];
    int rsp_word = 0;
    int rsp_mism = 0;
    int act_cycles = 0, busy_lo = 0, busy_hi = 0, busy_both = 0, load_overlap = 0;
    int dec_xfers = 0, fir_lo_in = 0, fir_hi_in = 0, acc_lo_in = 0, acc_hi_in = 0, e_tokens = 0, out_words = 0;

    always @(posedge clk) begin : monitor
        int e;
        logic s_fire, m_fire;
        e      = 0;
        s_fire = s_axis_tvalid && s_axis_tready;
        m_fire = m_axis_tvalid && m_axis_tready;
        if (!rst_n) begin
            if (s_axis_tready !== 1'b0 || m_axis_tvalid !== 1'b0) begin
                e++;
                $display("ERROR: s_axis_tready or m_axis_tvalid asserted during reset");
            end
            exp_rd    <= exp_wr;
            stalled_q <= 1'b0;
            rsp_word  = 0;
            rsp_mism  = 0;
        end else begin
            if (protocol_error !== 1'b0 && !err_allowed) begin
                e++;
                $display("ERROR: unexpected protocol_error");
            end
            if (s_fire && pres_is_header) begin
                hdr_cyc[headers % (MAXFR*4)] <= cycle;
                headers  <= headers + 1;
                fir_seen <= 1'b0;
            end
            if (s_fire && s_axis_tlast) begin
                last_in_cyc[frames_in % (MAXFR*4)] <= cycle;
                frames_in <= frames_in + 1;
            end
            if (dut.acc_lo_in_valid && dut.acc_lo_in_ready && !fir_seen && headers > 0) begin
                fir_first_cyc[(headers - 1) % (MAXFR*4)] <= cycle;
                fir_seen <= 1'b1;
            end
            if (stalled_q && (m_axis_tvalid !== 1'b1 || {m_axis_tlast, m_axis_tdata} !== stalled_word)) begin
                e++;
                $display("ERROR: response word changed while stalled");
            end
            stalled_q    <= m_axis_tvalid && !m_axis_tready;
            stalled_word <= {m_axis_tlast, m_axis_tdata};
            if (m_fire) begin
                words <= words + 1;
                if (rsp_word < 10) obs[rsp_word] = m_axis_tdata;
                if (exp_rd >= exp_wr) begin
                    e++;
                    $display("ERROR: unexpected response word %h", m_axis_tdata);
                end else begin
                    exp_rd <= exp_rd + 1;
                    if ({m_axis_tlast, m_axis_tdata} !== exp_words[exp_rd % 4096]) begin
                        e++;
                        rsp_mism = rsp_mism + 1;
                        $display("ERROR: response word %0d got %h last=%b expected %h last=%b", exp_rd,
                                 m_axis_tdata, m_axis_tlast, exp_words[exp_rd % 4096][31:0], exp_words[exp_rd % 4096][32]);
                    end
                end
                if (m_axis_tlast) begin
                    if (rsp_word != 9) begin
                        e++;
                        $display("ERROR: TLAST on response word %0d", rsp_word);
                    end
                    $display("RESULT phase=%0d frame=%0d fid=%02h ch0_low=%0d ch0_high=%0d ch0_dec=%0d ch1_low=%0d ch1_high=%0d ch1_dec=%0d mismatches=%0d",
                             phase, responses - phase_base, obs[0][31:24], {obs[2][15:0], obs[1]}, {obs[4][15:0], obs[3]},
                             obs[0][22:21], {obs[7][15:0], obs[6]}, {obs[9][15:0], obs[8]}, obs[5][22:21], rsp_mism);
                    rsp_cyc[responses % (MAXFR*4)] <= cycle;
                    responses <= responses + 1;
                    rsp_word  = 0;
                    rsp_mism  = 0;
                end else begin
                    rsp_word = rsp_word + 1;
                end
            end
            if (measure) begin
                act_cycles <= act_cycles + 1;
                if (!dut.fir_lo_in_ready) busy_lo <= busy_lo + 1;
                if (!dut.fir_hi_in_ready) busy_hi <= busy_hi + 1;
                if (!dut.fir_lo_in_ready && !dut.fir_hi_in_ready) busy_both <= busy_both + 1;
                if (s_fire && !pres_is_header && (!dut.fir_lo_in_ready || !dut.fir_hi_in_ready)) load_overlap <= load_overlap + 1;
                if (dut.dec_lo_valid && dut.dec_lo_ready) dec_xfers <= dec_xfers + 1;
                if (dut.fir_lo_in_valid && dut.fir_lo_in_ready) fir_lo_in <= fir_lo_in + 1;
                if (dut.fir_hi_in_valid && dut.fir_hi_in_ready) fir_hi_in <= fir_hi_in + 1;
                if (dut.acc_lo_in_valid && dut.acc_lo_in_ready) acc_lo_in <= acc_lo_in + 1;
                if (dut.acc_hi_in_valid && dut.acc_hi_in_ready) acc_hi_in <= acc_hi_in + 1;
                e_tokens <= e_tokens + (dut.fmt_lo_valid && dut.fmt_lo_ready) + (dut.fmt_hi_valid && dut.fmt_hi_ready);
                if (m_fire) out_words <= out_words + 1;
            end
        end
        err_mon <= err_mon + e;
    end

    // PS source helpers (control process only).
    int top_errors = 0;
    logic [7:0]  gap_pct = 8'd0;
    logic [31:0] rng_tx = 32'd1;
    int expected_responses = 0;

    task automatic present(input logic [32:0] word, input logic is_header, input int limit, output logic accepted);
        int c;
        rng_tx = xs32(rng_tx);
        if (chance(rng_tx, gap_pct)) repeat (1 + rng_tx[18:16]) @(posedge clk);
        s_axis_tvalid  <= 1'b1;
        s_axis_tdata   <= word[31:0];
        s_axis_tlast   <= word[32];
        pres_is_header <= is_header;
        @(posedge clk);
        c = 0;
        while (!s_axis_tready && c < limit) begin
            @(posedge clk);
            c++;
        end
        accepted = s_axis_tready;
        s_axis_tvalid <= 1'b0;
    endtask

    task automatic send_frame(input int k, input int stop_after);
        logic acc;
        if (stop_after == 256) begin
            for (int i = 0; i < 10; i++) exp_words[(exp_wr + i) % 4096] = rsp_mem[10*k + i];
            exp_wr = exp_wr + 10;
            expected_responses++;
        end
        for (int w = 0; w <= stop_after; w++) begin
            present(req_mem[257*k + w], w == 0, WAIT_LIMIT, acc);
            if (!acc) begin
                top_errors++;
                $display("ERROR: frame %0d word %0d not accepted within %0d cycles", k, w, WAIT_LIMIT);
            end
        end
    endtask

    // Malformed request built from model frame k; stops after the offending word.
    task automatic send_bad_frame(input int k, input int defect);
        logic [32:0] word;
        logic        acc;
        int          bad_word;
        bad_word = (defect <= HEADER_TLAST) ? 0 : (defect == RESERVED_BIT) ? 50 : (defect == CHANNEL_ORDER) ? 7 :
                   (defect == EARLY_TLAST) ? 100 : 256;
        for (int w = 0; w <= bad_word; w++) begin
            word = req_mem[257*k + w];
            if (w == bad_word) begin
                case (defect)
                    BAD_OPCODE:    word[31:24] = 8'd2;
                    BAD_LENGTH:    word[15:0]  = 16'd127;
                    HEADER_TLAST:  word[32]    = 1'b1;
                    RESERVED_BIT:  word[20]    = 1'b1;
                    CHANNEL_ORDER: word[16]    = ~word[16];
                    EARLY_TLAST:   word[32]    = 1'b1;
                    default:       word[32]    = 1'b0;
                endcase
                err_allowed = 1'b1;
            end
            present(word, w == 0, WAIT_LIMIT, acc);
            if (!acc) begin
                top_errors++;
                $display("ERROR: malformed frame word %0d not accepted", w);
            end
        end
        repeat (3) @(posedge clk);
        if (protocol_error !== 1'b1) begin
            top_errors++;
            $display("ERROR: protocol_error not latched for defect %0d", defect);
        end
        // A new request must be blocked and no response may appear (the monitor flags any word).
        present(req_mem[257*k], 1'b1, 2000, acc);
        if (acc || protocol_error !== 1'b1) begin
            top_errors++;
            $display("ERROR: request accepted or error cleared after defect %0d", defect);
        end
    endtask

    task automatic wait_responses(input int limit);
        int c;
        c = 0;
        while (exp_rd != exp_wr && c < limit) begin
            @(posedge clk);
            c++;
        end
        if (exp_rd != exp_wr) begin
            top_errors++;
            $display("ERROR: timeout waiting for responses (%0d of %0d words)", exp_rd, exp_wr);
        end
    endtask

    task automatic do_reset();
        s_axis_tvalid <= 1'b0;
        rst_n <= 1'b0;
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        err_allowed = 1'b0;
        @(posedge clk);
    endtask

    task automatic report_timing(input int n);
        int lat, sp, lat_min, lat_max, sp_min, sp_max;
        real sp_avg, sps;
        lat_min = 0; lat_max = 0; sp_min = 0; sp_max = 0;
        for (int f = 0; f < n; f++) begin
            lat = rsp_cyc[f] - hdr_cyc[f] + 1;
            sp  = (f + 1 < n) ? hdr_cyc[f + 1] - hdr_cyc[f] : 0;
            $display("TIMING frame=%0d latency=%0d spacing=%0d first_fir_output=%0d last_input=%0d",
                     f, lat, sp, fir_first_cyc[f] - hdr_cyc[f], last_in_cyc[f] - hdr_cyc[f]);
            if (f == 0 || lat < lat_min) lat_min = lat;
            if (f == 0 || lat > lat_max) lat_max = lat;
            if (f + 1 < n && (f == 0 || sp < sp_min)) sp_min = sp;
            if (f + 1 < n && (f == 0 || sp > sp_max)) sp_max = sp;
        end
        sp_avg = $itor(hdr_cyc[n - 1] - hdr_cyc[0]) / $itor(n - 1);
        sps    = 256.0 * CLOCK_HZ / sp_avg;
        $display("SUMMARY LANES=%0d FIFO_DEPTH=%0d frames=%0d latency_min=%0d latency_max=%0d spacing_min=%0d spacing_max=%0d spacing_avg=%0.1f",
                 LANES, FIFO_DEPTH, n, lat_min, lat_max, sp_min, sp_max, sp_avg);
        $display("SUMMARY throughput_at_100MHz=%0.1f samples/s (target 2000), frame_period_at_100MHz=%0.3f us",
                 sps, sp_avg / 100.0);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        rng_tx = xs32(seed ^ 32'h7e57_0001) | 32'd1;
        $display("tb_system: LANES=%0d FIFO_DEPTH=%0d seed %0d", LANES, FIFO_DEPTH, seed);
        do_reset();

        $display("phase 1: %0d frames back to back, continuous source, always-ready sink", nframes);
        phase      = 1;
        phase_base = responses;
        measure   <= 1'b1;
        for (int k = 0; k < nframes; k++) send_frame(k, 256);
        wait_responses(WAIT_LIMIT);
        measure   <= 1'b0;
        @(posedge clk);
        report_timing(nframes);
        $display("ACTIVITY cycles=%0d fir_busy_lo=%0d fir_busy_hi=%0d both_busy=%0d samples_loaded_while_fir_busy=%0d",
                 act_cycles, busy_lo, busy_hi, busy_both, load_overlap);
        $display("ACTIVITY decoder_transfers=%0d fir_lo_inputs=%0d fir_hi_inputs=%0d acc_lo_inputs=%0d acc_hi_inputs=%0d energy_tokens=%0d response_words=%0d",
                 dec_xfers, fir_lo_in, fir_hi_in, acc_lo_in, acc_hi_in, e_tokens, out_words);
        if (dec_xfers != 256*nframes || fir_lo_in != 256*nframes || fir_hi_in != 256*nframes ||
            acc_lo_in != 256*nframes || acc_hi_in != 256*nframes || e_tokens != 4*nframes || out_words != 10*nframes) begin
            top_errors++;
            $display("ERROR: stage transfer counts differ from 256/256/256/4/10 per frame");
        end

        $display("phase 2: %0d frames with 30%% source gaps and 40%% sink stalls plus long stalls", nframes);
        phase      = 2;
        phase_base = responses;
        gap_pct     <= 8'd30;
        stall_pct   <= 8'd40;
        long_stalls <= 1'b1;
        for (int k = 0; k < nframes; k++) send_frame(k, 256);
        wait_responses(WAIT_LIMIT);

        $display("phase 3: repeated frame ID (frame 1 twice)");
        phase      = 3;
        phase_base = responses;
        send_frame(1, 256);
        send_frame(1, 256);
        wait_responses(WAIT_LIMIT);

        $display("phase 4: malformed requests, each followed by reset and a legal frame");
        phase       = 4;
        phase_base  = responses;
        gap_pct     <= 8'd10;
        stall_pct   <= 8'd20;
        long_stalls <= 1'b0;
        for (int d = BAD_OPCODE; d <= MISSING_TLAST; d++) begin
            send_bad_frame(2, d);
            do_reset();
            send_frame(2, 256);
            wait_responses(WAIT_LIMIT);
        end

        $display("phase 5: reset after 150 sample words, then a legal frame");
        phase      = 5;
        phase_base = responses;
        send_frame(3, 150);
        do_reset();
        send_frame(3, 256);
        wait_responses(WAIT_LIMIT);
        repeat (200) @(posedge clk);

        $display("SUMMARY responses=%0d expected=%0d response_words=%0d seed=%0d", responses, expected_responses, words, seed);
        if (responses != expected_responses || words != 10 * expected_responses || expected_responses != 2 * nframes + 10) begin
            top_errors++;
            $display("ERROR: response count mismatch");
        end
        if (top_errors + err_mon + err_load == 0) begin
            $display("TEST PASSED: tb_system (LANES=%0d, seed %0d)", LANES, seed);
            $finish;
        end else begin
            $display("TEST FAILED: tb_system with %0d errors (LANES=%0d, seed %0d)", top_errors + err_mon + err_load, LANES, seed);
            $fatal(1, "tb_system failed");
        end
    end

    initial begin
        #(64'd400_000_000);
        $display("TEST FAILED: tb_system watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
