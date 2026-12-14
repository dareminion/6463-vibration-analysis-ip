`timescale 1ns/1ps
`default_nettype none

// Smoke bench for vibration_top. Expects in the working directory: low.mem, high.mem and
// request.hex, response.hex, count.txt from build/vectors/all (case 0 = silence, case 1 = 50/200 Hz tones).
// Parameters LANES/FIFO_DEPTH may be overridden at elaboration. Plusarg: +SEED=<n>.
// Prints exactly one "TEST PASSED" or "TEST FAILED" line.
module tb_vibration_top;
    parameter int LANES      = 4;
    parameter int FIFO_DEPTH = 4;
    localparam int MAXFR = 64;
    localparam int WAIT_LIMIT = 200_000;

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

    // Model vectors: {TLAST, TDATA} per line.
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
        if (nframes < 2 || req_mem[0][31:24] !== 8'd1 || req_mem[0][15:0] !== 16'd128 || rsp_mem[9][32] !== 1'b1) begin
            err_load = 1;
            $display("ERROR: vectors missing or malformed (count.txt=%0d)", nframes);
        end
    end

    // Response sink with random stalls.
    logic [7:0]  stall_pct = 8'd0;
    logic [31:0] rng_rd = 32'd1;
    always @(posedge clk) begin
        rng_rd        <= rst_n ? xs32(rng_rd) : (xs32(seed ^ 32'h0f0f_1234) | 32'd1);
        m_axis_tready <= !chance(rng_rd, stall_pct);
    end

    // Expected response words, appended by the control process; flushed on reset.
    logic [32:0] exp_words [0:1023];
    int exp_wr = 0;
    int exp_rd = 0;
    int words = 0;
    int responses = 0;
    int err_mon = 0;
    int frames_in = 0;      // frames fully accepted since the last reset
    int responses_rst = 0;  // responses completed since the last reset
    logic        pres_is_header = 1'b0;
    logic        stalled_q = 1'b0;
    logic [32:0] stalled_word = '0;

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
            exp_rd        <= exp_wr;
            frames_in     <= 0;
            responses_rst <= 0;
            stalled_q     <= 1'b0;
        end else begin
            if (protocol_error !== 1'b0) begin
                e++;
                $display("ERROR: protocol_error asserted on legal traffic");
            end
            if (s_fire && pres_is_header && frames_in != responses_rst) begin
                e++;
                $display("ERROR: header accepted before the previous response completed (%0d frames, %0d responses)",
                         frames_in, responses_rst);
            end
            if (s_fire && s_axis_tlast) frames_in <= frames_in + 1;
            if (stalled_q && (m_axis_tvalid !== 1'b1 || {m_axis_tlast, m_axis_tdata} !== stalled_word)) begin
                e++;
                $display("ERROR: response word changed while stalled");
            end
            stalled_q    <= m_axis_tvalid && !m_axis_tready;
            stalled_word <= {m_axis_tlast, m_axis_tdata};
            if (m_fire) begin
                words <= words + 1;
                if (exp_rd >= exp_wr) begin
                    e++;
                    $display("ERROR: unexpected response word %h", m_axis_tdata);
                end else begin
                    exp_rd <= exp_rd + 1;
                    if ({m_axis_tlast, m_axis_tdata} !== exp_words[exp_rd]) begin
                        e++;
                        $display("ERROR: response word %0d got %h last=%b expected %h last=%b", exp_rd,
                                 m_axis_tdata, m_axis_tlast, exp_words[exp_rd][31:0], exp_words[exp_rd][32]);
                    end
                end
                if (m_axis_tlast) begin
                    responses     <= responses + 1;
                    responses_rst <= responses_rst + 1;
                end
            end
        end
        err_mon <= err_mon + e;
    end

    int top_errors = 0;
    logic [7:0]  gap_pct = 8'd0;
    logic [31:0] rng_tx = 32'd1;

    task automatic present(input logic [32:0] word, input logic is_header);
        int c;
        rng_tx = xs32(rng_tx);
        if (chance(rng_tx, gap_pct)) repeat (1 + rng_tx[17:16]) @(posedge clk);
        s_axis_tvalid  <= 1'b1;
        s_axis_tdata   <= word[31:0];
        s_axis_tlast   <= word[32];
        pres_is_header <= is_header;
        @(posedge clk);
        c = 0;
        while (!s_axis_tready && c < WAIT_LIMIT) begin
            @(posedge clk);
            c++;
        end
        if (!s_axis_tready) begin
            top_errors++;
            $display("ERROR: input word not accepted within %0d cycles", WAIT_LIMIT);
        end
        s_axis_tvalid <= 1'b0;
    endtask

    // Sends words 0..stop_after of model frame k; a full frame also queues its expected response.
    task automatic send_frame(input int k, input int stop_after);
        if (stop_after == 256) begin
            for (int i = 0; i < 10; i++) exp_words[exp_wr + i] = rsp_mem[10*k + i];
            exp_wr = exp_wr + 10;
        end
        for (int w = 0; w <= stop_after; w++) present(req_mem[257*k + w], w == 0);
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
        @(posedge clk);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        rng_tx = xs32(seed ^ 32'h5a5a_0001) | 32'd1;
        $display("tb_vibration_top: LANES=%0d FIFO_DEPTH=%0d seed %0d", LANES, FIFO_DEPTH, seed);
        do_reset();

        $display("silence then 50/200 Hz tones; the second header is presented immediately and must be held");
        stall_pct <= 8'd30;
        send_frame(0, 256);
        send_frame(1, 256);
        wait_responses(WAIT_LIMIT);

        $display("output fully stalled for 300 cycles during a response");
        stall_pct <= 8'd100;
        send_frame(1, 256);
        repeat (300) @(posedge clk);
        stall_pct <= 8'd20;
        wait_responses(WAIT_LIMIT);

        $display("reset while idle, then tones");
        do_reset();
        send_frame(1, 256);
        wait_responses(WAIT_LIMIT);

        $display("reset after 100 sample words, then tones");
        gap_pct <= 8'd20;
        send_frame(0, 100);
        do_reset();
        send_frame(1, 256);
        wait_responses(WAIT_LIMIT);
        repeat (100) @(posedge clk);

        $display("responses %0d, response words %0d", responses, words);
        if (responses != 5 || words != 50) begin
            top_errors++;
            $display("ERROR: expected 5 responses and 50 words");
        end
        if (top_errors + err_mon + err_load == 0) begin
            $display("TEST PASSED: tb_vibration_top (LANES=%0d, seed %0d)", LANES, seed);
            $finish;
        end else begin
            $display("TEST FAILED: tb_vibration_top with %0d errors (LANES=%0d, seed %0d)",
                     top_errors + err_mon + err_load, LANES, seed);
            $fatal(1, "tb_vibration_top failed");
        end
    end

    initial begin
        #(64'd50_000_000);
        $display("TEST FAILED: tb_vibration_top watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
