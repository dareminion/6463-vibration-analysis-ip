`timescale 1ns/1ps
`default_nettype none

// Self-checking bench for fir_engine. Expects these files in the working directory:
//   low.mem, high.mem      taps (canonical or a model test-tap set)
//   s.hex, f_lo.hex, f_hi.hex, count.txt   from build/vectors/all (model traces, all cases back to back)
// Plusarg: +SEED=<n>. Prints exactly one "TEST PASSED" or "TEST FAILED" line.

module tb_fir_engine_harness #(
    parameter int BAND  = 0,
    parameter int LANES = 4,
    parameter int ID    = 0
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        go,
    input  wire logic [7:0]  gap_pct,
    input  wire logic [7:0]  stall_pct,
    input  wire logic        long_stalls,
    input  wire logic        check_period,
    input  wire logic        report,
    input  wire logic [31:0] seed,
    output logic        done,
    output logic        busy,
    output logic [31:0] errors
);
    localparam int MAXTOK = 256 * 64;
    localparam int GROUPS = 16 / LANES;

    logic [26:0] s_mem [0:MAXTOK-1];
    logic [25:0] f_mem [0:MAXTOK-1];
    int ntok = 0;
    int err_load = 0;

    initial begin : load_vectors
        integer fd, rc, nframes;
        nframes = 0;
        fd = $fopen("count.txt", "r");
        if (fd != 0) begin
            rc = $fscanf(fd, "%d", nframes);
            $fclose(fd);
        end
        ntok = 256 * nframes;
        $readmemh("s.hex", s_mem);
        if (nframes <= 0 || s_mem[0][17] !== 1'b1) begin
            err_load = 1;
            $display("ERROR fir[%0d]: vectors missing (count.txt=%0d, s.hex[0]=%h)", ID, nframes, s_mem[0]);
        end
    end
    if (BAND == 0) begin : g_lo_ref
        initial $readmemh("f_lo.hex", f_mem);
    end else begin : g_hi_ref
        initial $readmemh("f_hi.hex", f_mem);
    end

    logic        in_valid = 1'b0;
    logic        in_ready;
    logic [26:0] in_data = '0;
    logic        out_valid;
    logic        out_ready = 1'b0;
    logic [25:0] out_data;

    fir_engine #(.BAND(BAND), .LANES(LANES)) dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_ready(in_ready), .in_data(in_data),
        .out_valid(out_valid), .out_ready(out_ready), .out_data(out_data)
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

    // Source: holds valid and data until accepted; random gaps between tokens.
    logic [31:0] rng_in = 32'd1;
    int in_idx = 0;
    int accepted = 0;
    always @(posedge clk) begin
        if (!rst_n) begin
            in_valid <= 1'b0;
            in_idx   <= 0;
            accepted <= 0;
            rng_in   <= xs32(seed ^ (32'h5bd1e995 * (ID + 1))) | 32'd1;
        end else begin
            rng_in <= xs32(rng_in);
            if (in_valid && in_ready) begin
                accepted <= accepted + 1;
                in_idx   <= in_idx + 1;
                if (go && in_idx + 1 < ntok && !chance(rng_in, gap_pct)) begin
                    in_data  <= s_mem[in_idx + 1];
                    in_valid <= 1'b1;
                end else begin
                    in_valid <= 1'b0;
                end
            end else if (!in_valid && go && in_idx < ntok && !chance(rng_in, gap_pct)) begin
                in_data  <= s_mem[in_idx];
                in_valid <= 1'b1;
            end
        end
    end

    // Sink and scoreboard: in-order comparison, extra-output and stall-stability checks.
    logic [31:0] rng_out = 32'd1;
    int exp_idx = 0;
    int produced = 0;
    int stall_cnt = 0;
    int err_mon = 0;
    logic        stalled_q = 1'b0;
    logic [25:0] stalled_data = '0;
    logic        stall_now;
    assign stall_now = (stall_cnt != 0) || chance(rng_out, stall_pct);

    always @(posedge clk) begin : monitor
        int e;
        e = 0;
        if (!rst_n) begin
            out_ready <= 1'b0;
            exp_idx   <= 0;
            produced  <= 0;
            stall_cnt <= 0;
            stalled_q <= 1'b0;
            rng_out   <= xs32(seed ^ (32'h68e31da4 * (ID + 7))) | 32'd1;
        end else begin
            rng_out   <= xs32(rng_out);
            out_ready <= go && !stall_now;
            if (stall_cnt != 0) stall_cnt <= stall_cnt - 1;
            else if (long_stalls && rng_out[31:24] == 8'ha5) stall_cnt <= 24;
            if (out_valid && out_ready) begin
                produced <= produced + 1;
                exp_idx  <= exp_idx + 1;
                if (exp_idx >= ntok) begin
                    e++;
                    $display("ERROR fir[%0d] BAND=%0d LANES=%0d: extra output %h", ID, BAND, LANES, out_data);
                end else if (out_data !== f_mem[exp_idx]) begin
                    e++;
                    $display("ERROR fir[%0d] BAND=%0d LANES=%0d: F token %0d got %h expected %h",
                             ID, BAND, LANES, exp_idx, out_data, f_mem[exp_idx]);
                end
            end
            if (stalled_q && (out_valid !== 1'b1 || out_data !== stalled_data)) begin
                e++;
                $display("ERROR fir[%0d] BAND=%0d LANES=%0d: output changed while stalled", ID, BAND, LANES);
            end
            stalled_q    <= out_valid && !out_ready;
            stalled_data <= out_data;
        end
        err_mon <= err_mon + e;
    end

    int err_rst = 0;
    always @(posedge clk) begin
        if (!rst_n && (out_valid !== 1'b0 || in_ready !== 1'b0)) begin
            err_rst <= err_rst + 1;
            $display("ERROR fir[%0d]: valid or ready asserted during reset", ID);
        end
    end

    // Schedule measurement: cycles between accepted samples and first-output latency.
    int cycle = 0;
    int last_acc = 0;
    int first_acc = -1;
    int first_out = -1;
    int min_p = 0;
    int max_p = 0;
    int nper = 0;
    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (!rst_n) begin
            nper      <= 0;
            min_p     <= 0;
            max_p     <= 0;
            first_acc <= -1;
            first_out <= -1;
        end else begin
            if (in_valid && in_ready) begin
                if (first_acc < 0) begin
                    first_acc <= cycle;
                end else begin
                    if (nper == 0 || cycle - last_acc < min_p) min_p <= cycle - last_acc;
                    if (nper == 0 || cycle - last_acc > max_p) max_p <= cycle - last_acc;
                    nper <= nper + 1;
                end
                last_acc <= cycle;
            end
            if (out_valid && out_ready && first_out < 0) first_out <= cycle;
        end
    end

    int err_rep = 0;
    always @(posedge clk) begin
        if (report) begin
            $display("fir[%0d] BAND=%0d LANES=%0d: accepted %0d of %0d, produced %0d, cycles/sample min %0d max %0d over %0d intervals, first accept to first output %0d cycles",
                     ID, BAND, LANES, accepted, ntok, produced, min_p, max_p, nper, first_out - first_acc);
            if (accepted != ntok || produced != ntok) begin
                err_rep <= err_rep + 1;
                $display("ERROR fir[%0d]: count mismatch", ID);
            end else if (check_period && (min_p != GROUPS + 2 || max_p != GROUPS + 2)) begin
                err_rep <= err_rep + 1;
                $display("ERROR fir[%0d]: expected exactly %0d cycles/sample without stalls", ID, GROUPS + 2);
            end
        end
    end

    assign done   = (ntok > 0) && (accepted == ntok) && (exp_idx == ntok);
    assign busy   = rst_n && !in_ready;
    assign errors = err_load + err_mon + err_rst + err_rep;
endmodule

module tb_fir_engine;
    localparam int NCFG = 6;
    localparam int TIMEOUT_CYCLES = 1_000_000;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        go = 1'b0;
    logic        long_stalls = 1'b0;
    logic        check_period = 1'b0;
    logic        report = 1'b0;
    logic [7:0]  gap_pct = 8'd0;
    logic [7:0]  stall_pct = 8'd0;
    logic [31:0] seed = 32'd6463;
    wire  [NCFG-1:0]    done;
    wire  [NCFG-1:0]    busy;
    wire  [32*NCFG-1:0] err_flat;
    int top_errors = 0;

    always #5 clk = ~clk;

    for (genvar i = 0; i < NCFG; i++) begin : g_cfg
        localparam int B = i % 2;
        localparam int L = (i < 2) ? 1 : (i < 4) ? 4 : 16;
        tb_fir_engine_harness #(.BAND(B), .LANES(L), .ID(i)) u_h (
            .clk(clk), .rst_n(rst_n), .go(go), .gap_pct(gap_pct), .stall_pct(stall_pct),
            .long_stalls(long_stalls), .check_period(check_period), .report(report), .seed(seed),
            .done(done[i]), .busy(busy[i]), .errors(err_flat[32*i +: 32])
        );
    end

    task automatic pulse_reset(input int cycles);
        rst_n <= 1'b0;
        repeat (cycles) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
    endtask

    task automatic wait_all_done(input int pass_id);
        int c;
        c = 0;
        while (done != {NCFG{1'b1}} && c < TIMEOUT_CYCLES) begin
            @(posedge clk);
            c++;
        end
        if (done != {NCFG{1'b1}}) begin
            top_errors++;
            $display("ERROR: pass %0d timed out after %0d cycles (done=%b)", pass_id, c, done);
        end else begin
            $display("pass %0d: all configurations finished after %0d cycles", pass_id, c);
        end
        repeat (64) @(posedge clk);
        report <= 1'b1;
        @(posedge clk);
        report <= 1'b0;
        go     <= 1'b0;
        @(posedge clk);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        $display("tb_fir_engine: seed %0d, BAND 0/1 x LANES 1/4/16", seed);

        $display("pass 1: continuous input, always-ready output, schedule check");
        pulse_reset(4);
        gap_pct      <= 8'd0;
        stall_pct    <= 8'd0;
        long_stalls  <= 1'b0;
        check_period <= 1'b1;
        go           <= 1'b1;
        wait_all_done(1);
        check_period <= 1'b0;

        $display("pass 2: random input gaps (30%%) and output stalls (40%% plus long stalls)");
        pulse_reset(4);
        gap_pct     <= 8'd30;
        stall_pct   <= 8'd40;
        long_stalls <= 1'b1;
        go          <= 1'b1;
        wait_all_done(2);

        $display("pass 3: reset while product groups are in flight, then a full pass");
        pulse_reset(4);
        gap_pct     <= 8'd10;
        stall_pct   <= 8'd20;
        long_stalls <= 1'b0;
        go          <= 1'b1;
        repeat (777) @(posedge clk);
        begin : wait_busy
            int c;
            c = 0;
            while (!(busy[0] && busy[1] && busy[2] && busy[3]) && c < 10000) begin
                @(posedge clk);
                c++;
            end
            $display("pass 3: reset asserted with busy=%b", busy);
        end
        rst_n <= 1'b0;
        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        wait_all_done(3);

        begin : summary
            int total;
            total = top_errors;
            for (int i = 0; i < NCFG; i++) total += err_flat[32*i +: 32];
            if (total == 0) begin
                $display("TEST PASSED: tb_fir_engine (seed %0d)", seed);
                $finish;
            end else begin
                $display("TEST FAILED: tb_fir_engine with %0d errors (seed %0d)", total, seed);
                $fatal(1, "tb_fir_engine failed");
            end
        end
    end

    initial begin
        #(64'd100_000_000);
        $display("TEST FAILED: tb_fir_engine watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
