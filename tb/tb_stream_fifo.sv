`timescale 1ns/1ps
`default_nettype none

// Self-checking bench for stream_fifo against a reference queue (no input files).
// Plusarg: +SEED=<n>. Prints exactly one "TEST PASSED" or "TEST FAILED" line.

module tb_stream_fifo_harness #(
    parameter int WIDTH = 27,
    parameter int DEPTH = 4,
    parameter int ID    = 0
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        go,
    input  wire logic [7:0]  gap_pct,
    input  wire logic [7:0]  stall_pct,
    input  wire logic        report,
    input  wire logic        final_check,
    input  wire logic [31:0] seed,
    output logic        empty,
    output logic        full,
    output logic [31:0] errors
);
    localparam int QSIZE = 256;

    logic             in_valid = 1'b0;
    logic             in_ready;
    logic [WIDTH-1:0] in_data = '0;
    logic             out_valid;
    logic             out_ready = 1'b0;
    logic [WIDTH-1:0] out_data;

    stream_fifo #(.WIDTH(WIDTH), .DEPTH(DEPTH)) dut (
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

    function automatic logic [63:0] gen_data(input int k, input logic [31:0] s);
        logic [31:0] a, b;
        a = xs32(s ^ (k * 32'h9e3779b9) ^ (ID * 32'h7f4a7c15) ^ 32'h1);
        b = xs32(a ^ 32'hdeadbeef);
        return {a, b};
    endfunction

    // Producer: holds valid and data while the FIFO is full, random idle cycles otherwise.
    logic [31:0] rng_in = 32'd1;
    int sent = 0;
    always @(posedge clk) begin : producer
        logic [63:0] d;
        if (!rst_n) begin
            in_valid <= 1'b0;
            rng_in   <= xs32(seed ^ (32'h2545f491 * (ID + 1))) | 32'd1;
        end else begin
            rng_in <= xs32(rng_in);
            if (!in_valid || in_ready) begin
                if (go && !chance(rng_in, gap_pct)) begin
                    d        = gen_data(sent + (in_valid && in_ready ? 1 : 0), seed);
                    in_data  <= d[WIDTH-1:0];
                    in_valid <= 1'b1;
                end else begin
                    in_valid <= 1'b0;
                end
            end
            if (in_valid && in_ready) sent <= sent + 1;
        end
    end

    logic [31:0] rng_out = 32'd1;
    always @(posedge clk) begin
        if (!rst_n) begin
            out_ready <= 1'b0;
            rng_out   <= xs32(seed ^ (32'h9f2c4e1b * (ID + 9))) | 32'd1;
        end else begin
            rng_out   <= xs32(rng_out);
            out_ready <= go && !chance(rng_out, stall_pct);
        end
    end

    // Reference queue and cycle-exact flag checks.
    logic [WIDTH-1:0] ref_q [0:QSIZE-1];
    int head = 0;
    int tail = 0;
    int pushes = 0;
    int pops = 0;
    int discarded = 0;
    int simultaneous = 0;
    int held_full = 0;
    int empty_reads = 0;
    int reset_full = 0;
    int err_chk = 0;
    always @(posedge clk) begin : scoreboard_checker
        int e, count;
        e = 0;
        count = tail - head;
        if (!rst_n) begin
            if (in_ready !== 1'b0 || out_valid !== 1'b0) begin
                e++;
                $display("ERROR fifo[%0d] W=%0d D=%0d: ready or valid asserted during reset", ID, WIDTH, DEPTH);
            end
            discarded <= discarded + count;
            if (count == DEPTH) reset_full <= reset_full + 1;
            head <= 0;
            tail <= 0;
        end else begin
            if (in_ready !== (count < DEPTH)) begin
                e++;
                $display("ERROR fifo[%0d] W=%0d D=%0d: in_ready=%b with %0d stored", ID, WIDTH, DEPTH, in_ready, count);
            end
            if (out_valid !== (count > 0)) begin
                e++;
                $display("ERROR fifo[%0d] W=%0d D=%0d: out_valid=%b with %0d stored", ID, WIDTH, DEPTH, out_valid, count);
            end
            if (count > 0 && out_data !== ref_q[head % QSIZE]) begin
                e++;
                $display("ERROR fifo[%0d] W=%0d D=%0d: head %h expected %h", ID, WIDTH, DEPTH, out_data, ref_q[head % QSIZE]);
            end
            if (in_valid && in_ready) begin
                ref_q[tail % QSIZE] <= in_data;
                tail   <= tail + 1;
                pushes <= pushes + 1;
            end
            if (out_valid && out_ready) begin
                head <= head + 1;
                pops <= pops + 1;
            end
            if (in_valid && in_ready && out_valid && out_ready) simultaneous <= simultaneous + 1;
            if (in_valid && count == DEPTH) held_full <= held_full + 1;
            if (out_ready && count == 0) empty_reads <= empty_reads + 1;
        end
        err_chk <= err_chk + e;
    end

    int err_rep = 0;
    always @(posedge clk) begin
        if (report) begin
            $display("fifo[%0d] WIDTH=%0d DEPTH=%0d: pushes %0d pops %0d simultaneous %0d full-and-held %0d empty-reads %0d resets-while-full %0d",
                     ID, WIDTH, DEPTH, pushes, pops, simultaneous, held_full, empty_reads, reset_full);
        end
        if (final_check) begin
            if (pushes != pops + discarded || tail != head) begin
                err_rep <= err_rep + 1;
                $display("ERROR fifo[%0d]: %0d pushes vs %0d pops after drain", ID, pushes, pops);
            end
            if (simultaneous == 0 || held_full == 0 || empty_reads == 0 || reset_full == 0 || pushes < 8 * DEPTH) begin
                err_rep <= err_rep + 1;
                $display("ERROR fifo[%0d]: coverage hole (simultaneous/held/empty/reset-full/wrap)", ID);
            end
        end
    end

    assign empty  = (tail == head) && !in_valid;
    assign full   = (tail - head) == DEPTH;
    assign errors = err_chk + err_rep;
endmodule

module tb_stream_fifo;
    localparam int NCFG = 6;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        go = 1'b0;
    logic        report = 1'b0;
    logic        final_check = 1'b0;
    logic [7:0]  gap_pct = 8'd0;
    logic [7:0]  stall_pct = 8'd0;
    logic [31:0] seed = 32'd6463;
    wire  [NCFG-1:0]    empty;
    wire  [NCFG-1:0]    full;
    wire  [32*NCFG-1:0] err_flat;
    int top_errors = 0;

    always #5 clk = ~clk;

    for (genvar i = 0; i < NCFG; i++) begin : g_cfg
        localparam int W = (i < 3) ? 27 : 58;
        localparam int D = 2 + (i % 3);
        tb_stream_fifo_harness #(.WIDTH(W), .DEPTH(D), .ID(i)) u_h (
            .clk(clk), .rst_n(rst_n), .go(go), .gap_pct(gap_pct), .stall_pct(stall_pct),
            .report(report), .final_check(final_check), .seed(seed),
            .empty(empty[i]), .full(full[i]), .errors(err_flat[32*i +: 32])
        );
    end

    task automatic run_phase(input int cycles, input int gap, input int stall);
        gap_pct   <= gap;
        stall_pct <= stall;
        go        <= 1'b1;
        repeat (cycles) @(posedge clk);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        $display("tb_stream_fifo: seed %0d, WIDTH 27/58 x DEPTH 2/3/4", seed);
        rst_n <= 1'b0;
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);

        run_phase(2000, 10, 70);   // producer faster: mostly full, writes held
        run_phase(2000, 70, 10);   // consumer faster: mostly empty, empty reads
        run_phase(4000, 30, 30);   // balanced random traffic
        run_phase(1000, 0, 0);     // continuous: simultaneous push and pop every cycle

        // Reset while full: stop the consumer until every FIFO is full.
        run_phase(1, 0, 100);
        begin : wait_full
            int c;
            c = 0;
            while (full != {NCFG{1'b1}} && c < 1000) begin
                @(posedge clk);
                c++;
            end
            if (full != {NCFG{1'b1}}) begin
                top_errors++;
                $display("ERROR: FIFOs did not fill (full=%b)", full);
            end
        end
        rst_n <= 1'b0;
        repeat (2) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);

        run_phase(3000, 30, 30);

        // Drain: no new data, consumer always ready, then compare totals.
        run_phase(1, 100, 0);
        begin : wait_empty
            int c;
            c = 0;
            while (empty != {NCFG{1'b1}} && c < 1000) begin
                @(posedge clk);
                c++;
            end
            if (empty != {NCFG{1'b1}}) begin
                top_errors++;
                $display("ERROR: FIFOs did not drain (empty=%b)", empty);
            end
        end
        repeat (8) @(posedge clk);
        report      <= 1'b1;
        final_check <= 1'b1;
        @(posedge clk);
        report      <= 1'b0;
        final_check <= 1'b0;
        go          <= 1'b0;
        repeat (2) @(posedge clk);

        begin : summary
            int total;
            total = top_errors;
            for (int i = 0; i < NCFG; i++) total += err_flat[32*i +: 32];
            if (total == 0) begin
                $display("TEST PASSED: tb_stream_fifo (seed %0d)", seed);
                $finish;
            end else begin
                $display("TEST FAILED: tb_stream_fifo with %0d errors (seed %0d)", total, seed);
                $fatal(1, "tb_stream_fifo failed");
            end
        end
    end

    initial begin
        #(64'd10_000_000);
        $display("TEST FAILED: tb_stream_fifo watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
