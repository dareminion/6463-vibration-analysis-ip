`timescale 1ns/1ps
`default_nettype none

// Self-checking bench for energy_accumulator (no input files). Stimulus is generated in the bench;
// expected E tokens come from an independent 64-bit scoreboard updated on each accepted F token.
// Plusarg: +SEED=<n>. Prints exactly one "TEST PASSED" or "TEST FAILED" line.

module tb_energy_accumulator_harness #(
    parameter int BAND = 0,
    parameter int ID   = 0
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        go,
    input  wire logic [7:0]  gap_pct,
    input  wire logic [7:0]  stall_pct,
    input  wire logic        long_stalls,
    input  wire logic        report,
    input  wire logic        require_max,
    input  wire logic [31:0] nframes,
    input  wire logic [31:0] seed,
    output logic        done,
    output logic [31:0] progress,
    output logic [31:0] errors
);
    localparam int QSIZE = 64;
    localparam logic BAND_BIT = (BAND != 0);
    localparam logic [47:0] MAX_ENERGY = 48'h20_0000_0000;  // 128 * 2^30 = 2^37

    logic        in_valid = 1'b0;
    logic        in_ready;
    logic [25:0] in_data = '0;
    logic        out_valid;
    logic        out_ready = 1'b0;
    logic [57:0] out_data;

    energy_accumulator #(.BAND(BAND)) dut (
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

    // Frame f cycles through eight patterns; j is the token index within the frame (ch = j[0]).
    function automatic logic [15:0] sample_value(input int f, input int j, input logic [31:0] s);
        logic [31:0] r;
        r = xs32(s ^ (f * 32'h9e3779b9) ^ (j * 32'h85ebca6b) ^ 32'h1);
        case (f % 8)
            0:       return 16'h0000;                              // silence
            1:       return 16'h8000;                              // constant -32768: maximum energy
            2:       return 16'h7fff;                              // constant +32767
            3:       return j[1] ? 16'hcfc7 : 16'h3039;            // alternating -12345 / +12345 per channel
            4:       return (j >= 254) ? 16'h8000 : 16'h0000;      // last-only impulse
            5:       return r[15:0];                               // random full scale
            6:       return j[0] ? 16'h0001 : 16'h8000;            // ch0 maximum, ch1 tiny
            default: return {{7{r[8]}}, r[8:0]};                   // random 9-bit
        endcase
    endfunction

    function automatic logic [25:0] token(input int i, input logic [31:0] s);
        int f, j;
        logic [7:0] fid;
        f   = i / 256;
        j   = i % 256;
        fid = f * 37 + 5;
        return {fid, j[0], (j >= 254), sample_value(f, j, s)};
    endfunction

    logic [31:0] ntok;
    assign ntok = 32'd256 * nframes;

    logic [31:0] rng_in = 32'd1;
    int in_idx = 0;
    int accepted = 0;
    always @(posedge clk) begin
        if (!rst_n) begin
            in_valid <= 1'b0;
            in_idx   <= 0;
            accepted <= 0;
            rng_in   <= xs32(seed ^ (32'h27d4eb2f * (ID + 3))) | 32'd1;
        end else begin
            rng_in <= xs32(rng_in);
            if (in_valid && in_ready) begin
                accepted <= accepted + 1;
                in_idx   <= in_idx + 1;
                if (go && in_idx + 1 < ntok && !chance(rng_in, gap_pct)) begin
                    in_data  <= token(in_idx + 1, seed);
                    in_valid <= 1'b1;
                end else begin
                    in_valid <= 1'b0;
                end
            end else if (!in_valid && go && in_idx < ntok && !chance(rng_in, gap_pct)) begin
                in_data  <= token(in_idx, seed);
                in_valid <= 1'b1;
            end
        end
    end

    // Independent wide scoreboard: 64-bit sums per channel, expected E queued on window_end.
    logic [57:0] exp_q [0:QSIZE-1];
    logic [63:0] sb_sum0 = '0;
    logic [63:0] sb_sum1 = '0;
    int exp_wr = 0;
    int err_sb = 0;
    always @(posedge clk) begin : scoreboard
        logic signed [15:0] y;
        logic signed [63:0] yy;
        logic [63:0]        total;
        if (!rst_n) begin
            sb_sum0 <= '0;
            sb_sum1 <= '0;
            exp_wr  <= 0;
        end else if (in_valid && in_ready) begin
            y     = in_data[15:0];
            yy    = y;
            total = (in_data[17] ? sb_sum1 : sb_sum0) + yy * yy;
            if (in_data[16]) begin
                if (total >= (64'd1 << 48)) begin
                    err_sb <= err_sb + 1;
                    $display("ERROR acc[%0d]: scoreboard energy %0d exceeds 48 bits", ID, total);
                end
                exp_q[exp_wr % QSIZE] <= {in_data[25:18], in_data[17], BAND_BIT, total[47:0]};
                exp_wr <= exp_wr + 1;
                if (in_data[17]) sb_sum1 <= '0;
                else             sb_sum0 <= '0;
            end else if (in_data[17]) begin
                sb_sum1 <= total;
            end else begin
                sb_sum0 <= total;
            end
        end
    end

    logic [31:0] rng_out = 32'd1;
    int exp_rd = 0;
    int produced = 0;
    int stall_cnt = 0;
    int err_mon = 0;
    logic        seen_max = 1'b0;
    logic        stalled_q = 1'b0;
    logic [57:0] stalled_data = '0;
    logic        stall_now;
    assign stall_now = (stall_cnt != 0) || chance(rng_out, stall_pct);

    always @(posedge clk) begin : monitor
        int e;
        e = 0;
        if (!rst_n) begin
            out_ready <= 1'b0;
            exp_rd    <= 0;
            produced  <= 0;
            stall_cnt <= 0;
            stalled_q <= 1'b0;
            seen_max  <= 1'b0;
            rng_out   <= xs32(seed ^ (32'h165667b1 * (ID + 5))) | 32'd1;
        end else begin
            rng_out   <= xs32(rng_out);
            out_ready <= go && !stall_now;
            if (stall_cnt != 0) stall_cnt <= stall_cnt - 1;
            else if (long_stalls && rng_out[31:24] == 8'h5a) stall_cnt <= 30;
            if (out_valid && out_ready) begin
                produced <= produced + 1;
                if (exp_rd >= exp_wr) begin
                    e++;
                    $display("ERROR acc[%0d] BAND=%0d: unexpected E token %h", ID, BAND, out_data);
                end else begin
                    exp_rd <= exp_rd + 1;
                    if (out_data !== exp_q[exp_rd % QSIZE]) begin
                        e++;
                        $display("ERROR acc[%0d] BAND=%0d: E token %0d got %h expected %h",
                                 ID, BAND, exp_rd, out_data, exp_q[exp_rd % QSIZE]);
                    end
                end
                if (out_data[47:0] == MAX_ENERGY) seen_max <= 1'b1;
            end
            if (stalled_q && (out_valid !== 1'b1 || out_data !== stalled_data)) begin
                e++;
                $display("ERROR acc[%0d] BAND=%0d: output changed while stalled", ID, BAND);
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
            $display("ERROR acc[%0d]: valid or ready asserted during reset", ID);
        end
    end

    int err_rep = 0;
    always @(posedge clk) begin
        if (report) begin
            $display("acc[%0d] BAND=%0d: frames %0d, accepted %0d of %0d F tokens, produced %0d E tokens (expected %0d), maximum energy seen %0d",
                     ID, BAND, nframes, accepted, ntok, produced, 2 * nframes, seen_max);
            if (accepted != ntok || produced != 2 * nframes || exp_rd != exp_wr) begin
                err_rep <= err_rep + 1;
                $display("ERROR acc[%0d]: count mismatch", ID);
            end
            if (require_max && !seen_max) begin
                err_rep <= err_rep + 1;
                $display("ERROR acc[%0d]: maximum window energy 2^37 was not observed", ID);
            end
        end
    end

    assign done     = (ntok > 0) && (accepted == ntok) && (produced == 2 * nframes);
    assign progress = accepted;
    assign errors   = err_sb + err_mon + err_rst + err_rep;
endmodule

module tb_energy_accumulator;
    localparam int TIMEOUT_CYCLES = 500_000;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        go = 1'b0;
    logic        long_stalls = 1'b0;
    logic        report = 1'b0;
    logic        require_max = 1'b0;
    logic [7:0]  gap_pct = 8'd0;
    logic [7:0]  stall_pct = 8'd0;
    logic [31:0] nframes = 32'd16;
    logic [31:0] seed = 32'd6463;
    wire  [1:0]  done;
    wire  [63:0] progress;
    wire  [63:0] err_flat;
    int top_errors = 0;

    always #5 clk = ~clk;

    for (genvar b = 0; b < 2; b++) begin : g_band
        tb_energy_accumulator_harness #(.BAND(b), .ID(b)) u_h (
            .clk(clk), .rst_n(rst_n), .go(go), .gap_pct(gap_pct), .stall_pct(stall_pct),
            .long_stalls(long_stalls), .report(report), .require_max(require_max),
            .nframes(nframes), .seed(seed),
            .done(done[b]), .progress(progress[32*b +: 32]), .errors(err_flat[32*b +: 32])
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
        while (done != 2'b11 && c < TIMEOUT_CYCLES) begin
            @(posedge clk);
            c++;
        end
        if (done != 2'b11) begin
            top_errors++;
            $display("ERROR: pass %0d timed out after %0d cycles (done=%b)", pass_id, c, done);
        end else begin
            $display("pass %0d: finished after %0d cycles", pass_id, c);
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
        $display("tb_energy_accumulator: seed %0d, BAND 0 and 1", seed);

        $display("pass 1: 16 frames, no gaps or stalls (includes 2^37 maximum energy)");
        pulse_reset(4);
        nframes     <= 32'd16;
        gap_pct     <= 8'd0;
        stall_pct   <= 8'd0;
        long_stalls <= 1'b0;
        require_max <= 1'b1;
        go          <= 1'b1;
        wait_all_done(1);
        require_max <= 1'b0;

        $display("pass 2: 16 frames, 30%% input gaps, 50%% output stalls plus long stalls");
        pulse_reset(4);
        gap_pct     <= 8'd30;
        stall_pct   <= 8'd50;
        long_stalls <= 1'b1;
        go          <= 1'b1;
        wait_all_done(2);

        $display("pass 3: 8 frames with the output blocked 90%% of the time");
        pulse_reset(4);
        nframes     <= 32'd8;
        gap_pct     <= 8'd0;
        stall_pct   <= 8'd90;
        long_stalls <= 1'b1;
        go          <= 1'b1;
        wait_all_done(3);

        $display("pass 4: reset inside a window, then 16 clean frames");
        pulse_reset(4);
        nframes     <= 32'd16;
        gap_pct     <= 8'd20;
        stall_pct   <= 8'd20;
        long_stalls <= 1'b0;
        go          <= 1'b1;
        begin : wait_progress
            int c;
            c = 0;
            while (progress[31:0] < 300 && c < 10000) begin
                @(posedge clk);
                c++;
            end
        end
        rst_n <= 1'b0;
        repeat (2) @(posedge clk);
        rst_n <= 1'b1;
        wait_all_done(4);

        begin : summary
            int total;
            total = top_errors + err_flat[31:0] + err_flat[63:32];
            if (total == 0) begin
                $display("TEST PASSED: tb_energy_accumulator (seed %0d)", seed);
                $finish;
            end else begin
                $display("TEST FAILED: tb_energy_accumulator with %0d errors (seed %0d)", total, seed);
                $fatal(1, "tb_energy_accumulator failed");
            end
        end
    end

    initial begin
        #(64'd50_000_000);
        $display("TEST FAILED: tb_energy_accumulator watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
