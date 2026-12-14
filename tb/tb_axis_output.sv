`timescale 1ns/1ps
`default_nettype none

// Self-checking bench for axis_output (no input files). E tokens are scripted per sink; expected
// response words are computed independently. Plusarg: +SEED=<n>.
// Prints exactly one "TEST PASSED" or "TEST FAILED" line.
module tb_axis_output;
    localparam int MAXTOK = 64;
    localparam int MAXWORDS = 256;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        lo_valid = 1'b0;
    logic        lo_ready;
    logic [57:0] lo_data = '0;
    logic        hi_valid = 1'b0;
    logic        hi_ready;
    logic [57:0] hi_data = '0;
    logic        m_axis_tvalid;
    logic        m_axis_tready = 1'b0;
    logic [31:0] m_axis_tdata;
    logic        m_axis_tlast;
    logic        frame_done;
    logic [31:0] seed = 32'd6463;

    always #5 clk = ~clk;

    axis_output dut (
        .clk(clk), .rst_n(rst_n),
        .lo_valid(lo_valid), .lo_ready(lo_ready), .lo_data(lo_data),
        .hi_valid(hi_valid), .hi_ready(hi_ready), .hi_data(hi_data),
        .m_axis_tvalid(m_axis_tvalid), .m_axis_tready(m_axis_tready),
        .m_axis_tdata(m_axis_tdata), .m_axis_tlast(m_axis_tlast),
        .frame_done(frame_done)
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

    function automatic logic [57:0] etok(input logic [7:0] fid, input logic ch, input logic band, input logic [47:0] e);
        return {fid, ch, band, e};
    endfunction

    function automatic logic [1:0] decide(input logic [47:0] lo, input logic [47:0] hi);
        if (lo > hi) return 2'd1;
        if (hi > lo) return 2'd2;
        return 2'd0;
    endfunction

    int cycle = 0;
    always @(posedge clk) cycle <= cycle + 1;

    // Scripted sinks: tokens are appended by the control process and sent in order.
    logic [57:0] lo_tok [0:MAXTOK-1];
    logic [57:0] hi_tok [0:MAXTOK-1];
    int n_lo = 0;
    int n_hi = 0;
    int lo_idx = 0;
    int hi_idx = 0;
    int lo_start = 0;
    int hi_start = 0;
    logic [7:0]  gap_pct = 8'd0;
    logic [31:0] rng_lo = 32'h1111_2223;
    logic [31:0] rng_hi = 32'h4444_5557;

    always @(posedge clk) begin
        rng_lo <= rst_n ? xs32(rng_lo) : (xs32(seed ^ 32'h1111_2223) | 32'd1);
        if (!rst_n) begin
            lo_valid <= 1'b0;
        end else if (lo_valid && lo_ready) begin
            lo_idx <= lo_idx + 1;
            if (lo_idx + 1 < n_lo && !chance(rng_lo, gap_pct)) begin
                lo_data  <= lo_tok[lo_idx + 1];
                lo_valid <= 1'b1;
            end else begin
                lo_valid <= 1'b0;
            end
        end else if (!lo_valid && lo_idx < n_lo && cycle >= lo_start && !chance(rng_lo, gap_pct)) begin
            lo_data  <= lo_tok[lo_idx];
            lo_valid <= 1'b1;
        end
    end

    always @(posedge clk) begin
        rng_hi <= rst_n ? xs32(rng_hi) : (xs32(seed ^ 32'h4444_5557) | 32'd1);
        if (!rst_n) begin
            hi_valid <= 1'b0;
        end else if (hi_valid && hi_ready) begin
            hi_idx <= hi_idx + 1;
            if (hi_idx + 1 < n_hi && !chance(rng_hi, gap_pct)) begin
                hi_data  <= hi_tok[hi_idx + 1];
                hi_valid <= 1'b1;
            end else begin
                hi_valid <= 1'b0;
            end
        end else if (!hi_valid && hi_idx < n_hi && cycle >= hi_start && !chance(rng_hi, gap_pct)) begin
            hi_data  <= hi_tok[hi_idx];
            hi_valid <= 1'b1;
        end
    end

    // Response sink: random stalls, or "every word" mode (ready only every third cycle).
    logic [7:0]  stall_pct = 8'd0;
    logic        stall_every = 1'b0;
    logic [31:0] rng_rd = 32'h9999_aaab;
    always @(posedge clk) begin
        rng_rd <= rst_n ? xs32(rng_rd) : (xs32(seed ^ 32'h9999_aaab) | 32'd1);
        if (stall_every) m_axis_tready <= (cycle % 3 == 2);
        else             m_axis_tready <= !chance(rng_rd, stall_pct);
    end

    // Expected response words {TLAST, TDATA}, appended by the control process.
    logic [32:0] exp_words [0:MAXWORDS-1];
    int exp_wr = 0;
    int exp_rd = 0;
    int words = 0;
    int completions = 0;
    int err_mon = 0;
    logic [3:0]  model_full = 4'b0;  // slots {hi1, hi0, lo1, lo0}
    logic        stalled_q = 1'b0;
    logic [32:0] stalled_word = '0;

    always @(posedge clk) begin : monitor
        int e;
        logic fire;
        logic [1:0] ls, hs;
        logic [3:0] next_full;
        e    = 0;
        fire = m_axis_tvalid && m_axis_tready;
        ls   = {1'b0, lo_data[49]};
        hs   = {1'b1, hi_data[49]};
        if (!rst_n) begin
            if (m_axis_tvalid !== 1'b0 || frame_done !== 1'b0 || lo_ready !== 1'b0 || hi_ready !== 1'b0) begin
                e++;
                $display("ERROR: outputs or readies asserted during reset");
            end
            model_full <= 4'b0;
            exp_rd     <= exp_wr;
            stalled_q  <= 1'b0;
        end else begin
            if (frame_done !== (fire && m_axis_tlast)) begin
                e++;
                $display("ERROR: frame_done=%b on handshake=%b tlast=%b", frame_done, fire, m_axis_tlast);
            end
            if (stalled_q && (m_axis_tvalid !== 1'b1 || {m_axis_tlast, m_axis_tdata} !== stalled_word)) begin
                e++;
                $display("ERROR: response word changed while stalled");
            end
            stalled_q    <= m_axis_tvalid && !m_axis_tready;
            stalled_word <= {m_axis_tlast, m_axis_tdata};
            if (fire) begin
                words <= words + 1;
                if (exp_rd >= exp_wr) begin
                    e++;
                    $display("ERROR: unexpected response word %h last=%b", m_axis_tdata, m_axis_tlast);
                end else begin
                    exp_rd <= exp_rd + 1;
                    if ({m_axis_tlast, m_axis_tdata} !== exp_words[exp_rd]) begin
                        e++;
                        $display("ERROR: response word %0d got %h last=%b expected %h last=%b", exp_rd,
                                 m_axis_tdata, m_axis_tlast, exp_words[exp_rd][31:0], exp_words[exp_rd][32]);
                    end
                end
                if (m_axis_tlast) completions <= completions + 1;
            end
            if (lo_valid && model_full[ls] && lo_ready) begin
                e++;
                $display("ERROR: low token accepted into an occupied slot");
            end
            if (lo_valid && !model_full[ls] && lo_ready !== 1'b1) begin
                e++;
                $display("ERROR: free low slot not ready");
            end
            if (hi_valid && model_full[hs] && hi_ready) begin
                e++;
                $display("ERROR: high token accepted into an occupied slot");
            end
            if (hi_valid && !model_full[hs] && hi_ready !== 1'b1) begin
                e++;
                $display("ERROR: free high slot not ready");
            end
            next_full = model_full;
            if (fire && m_axis_tlast) next_full = 4'b0;
            if (lo_valid && lo_ready) next_full[ls] = 1'b1;
            if (hi_valid && hi_ready) next_full[hs] = 1'b1;
            model_full <= next_full;
        end
        err_mon <= err_mon + e;
    end

    // Control helpers.
    int top_errors = 0;
    int legal_sets = 0;

    task automatic add_lo(input logic [57:0] t);
        lo_tok[n_lo] = t;
        n_lo = n_lo + 1;
    endtask

    task automatic add_hi(input logic [57:0] t);
        hi_tok[n_hi] = t;
        n_hi = n_hi + 1;
    endtask

    task automatic push_word(input logic last, input logic [31:0] data);
        exp_words[exp_wr] = {last, data};
        exp_wr = exp_wr + 1;
    endtask

    task automatic expect_response(input logic [7:0] fid, input logic [47:0] l0, input logic [47:0] h0,
                                   input wire logic [47:0] l1, input logic [47:0] h1);
        push_word(1'b0, {fid, 1'b0, decide(l0, h0), 21'd0});
        push_word(1'b0, l0[31:0]);
        push_word(1'b0, {16'd0, l0[47:32]});
        push_word(1'b0, h0[31:0]);
        push_word(1'b0, {16'd0, h0[47:32]});
        push_word(1'b0, {fid, 1'b1, decide(l1, h1), 21'd0});
        push_word(1'b0, l1[31:0]);
        push_word(1'b0, {16'd0, l1[47:32]});
        push_word(1'b0, h1[31:0]);
        push_word(1'b1, {16'd0, h1[47:32]});
    endtask

    // A legal set; reverse sends channel 1 before channel 0 on both sinks.
    task automatic legal_set(input logic [7:0] fid, input logic [47:0] l0, input logic [47:0] h0,
                             input wire logic [47:0] l1, input logic [47:0] h1, input logic reverse);
        if (reverse) begin
            add_lo(etok(fid, 1'b1, 1'b0, l1));
            add_lo(etok(fid, 1'b0, 1'b0, l0));
            add_hi(etok(fid, 1'b1, 1'b1, h1));
            add_hi(etok(fid, 1'b0, 1'b1, h0));
        end else begin
            add_lo(etok(fid, 1'b0, 1'b0, l0));
            add_lo(etok(fid, 1'b1, 1'b0, l1));
            add_hi(etok(fid, 1'b0, 1'b1, h0));
            add_hi(etok(fid, 1'b1, 1'b1, h1));
        end
        expect_response(fid, l0, h0, l1, h1);
        legal_sets++;
    endtask

    task automatic wait_idle(input int limit);
        int c;
        c = 0;
        while (!(lo_idx == n_lo && hi_idx == n_hi && exp_rd == exp_wr && !lo_valid && !hi_valid) && c < limit) begin
            @(posedge clk);
            c++;
        end
        if (c >= limit) begin
            top_errors++;
            $display("ERROR: timeout waiting for tokens/responses (lo %0d/%0d hi %0d/%0d words %0d/%0d)",
                     lo_idx, n_lo, hi_idx, n_hi, exp_rd, exp_wr);
        end
    endtask

    task automatic expect_silence(input int cycles);
        int c;
        c = 0;
        while (!(lo_idx == n_lo && hi_idx == n_hi) && c < 1000) begin
            @(posedge clk);
            c++;
        end
        repeat (cycles) begin
            @(posedge clk);
            if (m_axis_tvalid !== 1'b0) begin
                top_errors++;
                $display("ERROR: response offered for a mismatched set");
            end
        end
    endtask

    task automatic do_reset();
        rst_n <= 1'b0;
        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        $display("tb_axis_output: seed %0d", seed);
        do_reset();

        $display("skewed bands: low tokens first, high tokens 40 cycles later");
        lo_start = cycle;
        hi_start = cycle + 40;
        legal_set(8'h31, 48'd1000, 48'd999, 48'd5, 48'd7, 1'b0);
        wait_idle(2000);

        $display("reversed channel arrival, equal energies and high-bit compare");
        hi_start = cycle;
        legal_set(8'h32, 48'd123456789, 48'd123456789, 48'h8000_0000_0005, 48'h8000_0000_0004, 1'b1);
        wait_idle(2000);

        $display("back-to-back sets with occupied slots and random output stalls");
        gap_pct   <= 8'd20;
        stall_pct <= 8'd50;
        legal_set(8'h33, 48'h20_0000_0000, 48'd0, 48'd0, 48'h20_0000_0000, 1'b0);
        legal_set(8'h34, 48'd0, 48'd0, 48'd0, 48'd0, 1'b1);
        legal_set(8'h33, 48'hffff_ffff_ffff, 48'hffff_ffff_fffe, 48'h0001_0000_0000, 48'h0000_ffff_ffff, 1'b0);
        wait_idle(5000);

        $display("output stalled before every handshake, including the last word");
        stall_every <= 1'b1;
        legal_set(8'h35, 48'd77, 48'd78, 48'd79, 48'd79, 1'b0);
        wait_idle(2000);
        stall_every <= 1'b0;
        stall_pct   <= 8'd30;

        $display("reset in the middle of a response, then recovery");
        legal_set(8'h36, 48'd10, 48'd20, 48'd30, 48'd40, 1'b0);
        legal_sets--;
        begin : wait_partial
            int c;
            c = 0;
            while (exp_rd < exp_wr - 6 && c < 2000) begin
                @(posedge clk);
                c++;
            end
        end
        do_reset();
        legal_set(8'h37, 48'd50, 48'd40, 48'd30, 48'd20, 1'b0);
        wait_idle(2000);

        $display("mismatched frame IDs: no response, then reset and recovery");
        add_lo(etok(8'h98, 1'b0, 1'b0, 48'd1));
        add_lo(etok(8'h98, 1'b1, 1'b0, 48'd2));
        add_hi(etok(8'h98, 1'b0, 1'b1, 48'd3));
        add_hi(etok(8'h99, 1'b1, 1'b1, 48'd4));
        expect_silence(300);
        do_reset();
        legal_set(8'h3a, 48'd9, 48'd8, 48'd7, 48'd6, 1'b1);
        wait_idle(2000);

        $display("wrong band on the low sink: no response, then reset and recovery");
        add_lo(etok(8'h9a, 1'b0, 1'b1, 48'd1));
        add_lo(etok(8'h9a, 1'b1, 1'b0, 48'd2));
        add_hi(etok(8'h9a, 1'b0, 1'b1, 48'd3));
        add_hi(etok(8'h9a, 1'b1, 1'b1, 48'd4));
        expect_silence(300);
        do_reset();
        legal_set(8'h3b, 48'd100, 48'd100, 48'd0, 48'd1, 1'b0);
        wait_idle(2000);
        repeat (50) @(posedge clk);

        $display("legal sets %0d, completed responses %0d, response words %0d", legal_sets, completions, words);
        if (completions != legal_sets || legal_sets != 9) begin
            top_errors++;
            $display("ERROR: expected 9 completed responses");
        end
        if (top_errors + err_mon == 0) begin
            $display("TEST PASSED: tb_axis_output (seed %0d)", seed);
            $finish;
        end else begin
            $display("TEST FAILED: tb_axis_output with %0d errors (seed %0d)", top_errors + err_mon, seed);
            $fatal(1, "tb_axis_output failed");
        end
    end

    initial begin
        #(64'd5_000_000);
        $display("TEST FAILED: tb_axis_output watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
