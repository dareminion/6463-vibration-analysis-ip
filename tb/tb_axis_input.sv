`timescale 1ns/1ps
`default_nettype none

// Self-checking bench for axis_input (no input files). Both FIFO readies are modelled
// independently; frame_done is emulated a random delay after each legal frame's last sample.
// Plusarg: +SEED=<n>. Prints exactly one "TEST PASSED" or "TEST FAILED" line.
module tb_axis_input;
    localparam int NO_DEFECT      = 0;
    localparam int BAD_OPCODE     = 1;
    localparam int BAD_LENGTH     = 2;
    localparam int HEADER_TLAST   = 3;
    localparam int RESERVED_BIT   = 4;
    localparam int CHANNEL_ORDER  = 5;
    localparam int EARLY_TLAST    = 6;
    localparam int MISSING_TLAST  = 7;
    localparam int WAIT_LIMIT     = 2000;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        s_axis_tvalid = 1'b0;
    logic        s_axis_tready;
    logic [31:0] s_axis_tdata = '0;
    logic        s_axis_tlast = 1'b0;
    logic        lo_valid, hi_valid;
    logic        lo_ready = 1'b0;
    logic        hi_ready = 1'b0;
    logic [26:0] lo_data, hi_data;
    logic        frame_done = 1'b0;
    logic        protocol_error;
    logic [31:0] seed = 32'd6463;

    always #5 clk = ~clk;

    axis_input dut (
        .clk(clk), .rst_n(rst_n),
        .s_axis_tvalid(s_axis_tvalid), .s_axis_tready(s_axis_tready),
        .s_axis_tdata(s_axis_tdata), .s_axis_tlast(s_axis_tlast),
        .lo_valid(lo_valid), .lo_ready(lo_ready), .lo_data(lo_data),
        .hi_valid(hi_valid), .hi_ready(hi_ready), .hi_data(hi_data),
        .frame_done(frame_done), .protocol_error(protocol_error)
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

    function automatic logic [15:0] sample_val(input logic [7:0] fid, input int w);
        logic [31:0] r;
        r = xs32(seed ^ ({24'd0, fid} * 32'h01000193) ^ (w * 32'h9e3779b9) ^ 32'h5);
        return r[15:0];
    endfunction

    function automatic logic [26:0] exp_token(input logic [7:0] fid, input int w);
        return {fid, ((w - 1) % 2 == 1), (w == 1), (w >= 255), sample_val(fid, w)};
    endfunction

    // Independent FIFO readiness (never depends on valid), with occasional long stalls.
    logic [7:0]  lo_stall_pct = 8'd0;
    logic [7:0]  hi_stall_pct = 8'd0;
    logic [31:0] rng_lo = 32'h1234_5671;
    logic [31:0] rng_hi = 32'h0bad_cafe;
    int lo_hold = 0;
    int hi_hold = 0;
    always @(posedge clk) begin
        rng_lo   <= rst_n ? xs32(rng_lo) : (xs32(seed ^ 32'h1234_5671) | 32'd1);
        rng_hi   <= rst_n ? xs32(rng_hi) : (xs32(seed ^ 32'h0bad_cafe) | 32'd1);
        lo_ready <= (lo_hold == 0) && !chance(rng_lo, lo_stall_pct);
        hi_ready <= (hi_hold == 0) && !chance(rng_hi, hi_stall_pct);
        if (lo_hold != 0) lo_hold <= lo_hold - 1;
        else if (lo_stall_pct != 0 && rng_lo[31:24] == 8'h3c) lo_hold <= 20;
        if (hi_hold != 0) hi_hold <= hi_hold - 1;
        else if (hi_stall_pct != 0 && rng_hi[31:24] == 8'hc3) hi_hold <= 20;
    end

    // Description of the word currently presented on s_axis (set together with TDATA).
    logic       pres_is_header = 1'b0;
    logic       pres_legal = 1'b1;
    int         pres_word = 0;
    logic [7:0] pres_fid = '0;

    logic last_legal_fire;
    assign last_legal_fire = s_axis_tvalid && s_axis_tready && !pres_is_header && pres_legal && pres_word == 256;

    // frame_done emulation: 0 idle, 1 counting down, 2 pulse high for one cycle.
    int fd_state = 0;
    int fd_cnt = 0;
    logic [31:0] rng_fd = 32'h7777_1111;
    always @(posedge clk) begin
        rng_fd <= rst_n ? xs32(rng_fd) : (xs32(seed ^ 32'h7777_1111) | 32'd1);
        if (!rst_n) begin
            fd_state   <= 0;
            fd_cnt     <= 0;
            frame_done <= 1'b0;
        end else begin
            case (fd_state)
                0: if (last_legal_fire) begin
                       fd_state <= 1;
                       fd_cnt   <= 3 + (rng_fd % 37);
                   end
                1: if (fd_cnt == 0) begin
                       frame_done <= 1'b1;
                       fd_state   <= 2;
                   end else begin
                       fd_cnt <= fd_cnt - 1;
                   end
                default: begin
                    frame_done <= 1'b0;
                    fd_state   <= 0;
                end
            endcase
        end
    end

    // Protocol monitor.
    int err_mon = 0;
    int frame_lo = 0;
    int frame_hi = 0;
    int total_lo = 0;
    int total_hi = 0;
    int frames_ok = 0;
    int violations = 0;
    logic err_expected = 1'b0;
    always @(posedge clk) begin : monitor
        int e;
        logic ax;
        e  = 0;
        ax = s_axis_tvalid && s_axis_tready;
        if (!rst_n) begin
            if (s_axis_tready !== 1'b0 || lo_valid !== 1'b0 || hi_valid !== 1'b0) begin
                e++;
                $display("ERROR: tready or enqueue valid asserted during reset");
            end
            err_expected <= 1'b0;
            frame_lo     <= 0;
            frame_hi     <= 0;
        end else begin
            if (lo_valid !== hi_valid) begin
                e++;
                $display("ERROR: lo_valid=%b hi_valid=%b are not atomic", lo_valid, hi_valid);
            end
            if (lo_valid && lo_data !== hi_data) begin
                e++;
                $display("ERROR: copies differ lo=%h hi=%h", lo_data, hi_data);
            end
            if (lo_valid && !(lo_ready && hi_ready)) begin
                e++;
                $display("ERROR: enqueue valid asserted without both FIFO readies");
            end
            if (lo_valid && !ax) begin
                e++;
                $display("ERROR: token forwarded without an accepted input word");
            end
            if (protocol_error !== err_expected) begin
                e++;
                $display("ERROR: protocol_error=%b expected %b", protocol_error, err_expected);
            end
            if (protocol_error && s_axis_tready) begin
                e++;
                $display("ERROR: input ready while protocol_error is latched");
            end
            if (fd_state != 0 && s_axis_tready) begin
                e++;
                $display("ERROR: header accepted before frame_done");
            end
            if (ax) begin
                if (!pres_legal) begin
                    violations   <= violations + 1;
                    err_expected <= 1'b1;
                    if (lo_valid || hi_valid) begin
                        e++;
                        $display("ERROR: offending word %0d was enqueued", pres_word);
                    end
                    if (!pres_is_header && frame_lo != pres_word - 1) begin
                        e++;
                        $display("ERROR: %0d tokens forwarded before offending word %0d", frame_lo, pres_word);
                    end
                end else if (pres_is_header) begin
                    if (lo_valid || hi_valid) begin
                        e++;
                        $display("ERROR: header was enqueued");
                    end
                    frame_lo <= 0;
                    frame_hi <= 0;
                end else begin
                    if (!(lo_valid && lo_ready && hi_valid && hi_ready)) begin
                        e++;
                        $display("ERROR: legal word %0d accepted but not enqueued on both paths", pres_word);
                    end else if (lo_data !== exp_token(pres_fid, pres_word)) begin
                        e++;
                        $display("ERROR: word %0d token %h expected %h", pres_word, lo_data, exp_token(pres_fid, pres_word));
                    end
                    if (pres_word == 256) begin
                        if (frame_lo + 1 != 256 || frame_hi + 1 != 256) begin
                            e++;
                            $display("ERROR: frame %h forwarded %0d/%0d tokens", pres_fid, frame_lo + 1, frame_hi + 1);
                        end else begin
                            frames_ok <= frames_ok + 1;
                        end
                    end
                end
            end
            if (lo_valid && lo_ready) begin
                frame_lo <= frame_lo + 1;
                total_lo <= total_lo + 1;
            end
            if (hi_valid && hi_ready) begin
                frame_hi <= frame_hi + 1;
                total_hi <= total_hi + 1;
            end
        end
        err_mon <= err_mon + e;
    end

    // Source helpers (control process only).
    logic [31:0] rng_tx = 32'h2468_ace1;
    logic [7:0]  gap_pct = 8'd0;
    int top_errors = 0;
    int blocked_checks = 0;
    int legal_frames = 0;
    int defect_word = 0;

    task automatic present(input logic [31:0] data, input logic last, input logic is_header,
                           input wire logic legal, input int word, input logic [7:0] fid,
                           input int limit, output logic accepted);
        int c;
        rng_tx = xs32(rng_tx);
        if (chance(rng_tx, gap_pct)) repeat (1 + rng_tx[17:16]) @(posedge clk);
        s_axis_tvalid  <= 1'b1;
        s_axis_tdata   <= data;
        s_axis_tlast   <= last;
        pres_is_header <= is_header;
        pres_legal     <= legal;
        pres_word      <= word;
        pres_fid       <= fid;
        @(posedge clk);
        c = 0;
        while (!s_axis_tready && c < limit) begin
            @(posedge clk);
            c++;
        end
        accepted = s_axis_tready;
        s_axis_tvalid <= 1'b0;
    endtask

    task automatic verify_blocked(input logic [7:0] fid);
        logic acc;
        present({8'd1, fid, 16'd128}, 1'b0, 1'b1, 1'b1, 0, fid, 100, acc);
        if (acc) begin
            top_errors++;
            $display("ERROR: request accepted after protocol error");
        end else begin
            blocked_checks++;
        end
    endtask

    // Sends a request with an optional defect; stops after word stop_after (for mid-frame resets).
    task automatic send_frame(input logic [7:0] fid, input int defect, input int defect_word, input int stop_after);
        logic [31:0] data;
        logic        last, legal, acc, ok;
        int          w;
        data  = {8'd1, fid, 16'd128};
        last  = 1'b0;
        legal = 1'b1;
        if (defect == BAD_OPCODE)   begin data[31:24] = 8'd2;    legal = 1'b0; end
        if (defect == BAD_LENGTH)   begin data[15:0]  = 16'd127; legal = 1'b0; end
        if (defect == HEADER_TLAST) begin last = 1'b1;           legal = 1'b0; end
        present(data, last, 1'b1, legal, 0, fid, WAIT_LIMIT, acc);
        ok = acc && legal;
        if (!acc) begin
            top_errors++;
            $display("ERROR: header %h not accepted", fid);
        end else if (!legal) begin
            verify_blocked(fid);
        end
        w = 1;
        while (ok && w <= stop_after) begin
            data  = {15'd0, ((w - 1) % 2 == 1), sample_val(fid, w)};
            last  = (w == 256);
            legal = 1'b1;
            if (w == defect_word) begin
                if (defect == RESERVED_BIT)  begin data[20] = 1'b1;      legal = 1'b0; end
                if (defect == CHANNEL_ORDER) begin data[16] = ~data[16]; legal = 1'b0; end
                if (defect == EARLY_TLAST)   begin last = 1'b1;          legal = 1'b0; end
                if (defect == MISSING_TLAST) begin last = 1'b0;          legal = 1'b0; end
            end
            present(data, last, 1'b0, legal, w, fid, WAIT_LIMIT, acc);
            if (!acc) begin
                top_errors++;
                $display("ERROR: frame %h word %0d not accepted", fid, w);
                ok = 1'b0;
            end else if (!legal) begin
                verify_blocked(fid);
                ok = 1'b0;
            end
            w++;
        end
        if (ok && stop_after == 256) legal_frames++;
    endtask

    task automatic do_reset();
        s_axis_tvalid <= 1'b0;
        rst_n <= 1'b0;
        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
    endtask

    task automatic set_traffic(input int lo_pct, input int hi_pct, input int gap);
        lo_stall_pct <= lo_pct;
        hi_stall_pct <= hi_pct;
        gap_pct      <= gap;
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 32'd6463;
        rng_tx = xs32(seed ^ 32'h2468_ace1) | 32'd1;
        $display("tb_axis_input: seed %0d", seed);
        do_reset();

        $display("legal frames: symmetric, repeated ID with asymmetric stalls, reversed asymmetry");
        set_traffic(0, 0, 0);
        send_frame(8'h21, NO_DEFECT, 0, 256);
        set_traffic(20, 60, 20);
        send_frame(8'h21, NO_DEFECT, 0, 256);
        set_traffic(70, 10, 50);
        send_frame(8'h22, NO_DEFECT, 0, 256);

        $display("malformed requests, each followed by reset and a legal frame");
        set_traffic(25, 25, 20);
        for (int d = BAD_OPCODE; d <= MISSING_TLAST; d++) begin
            defect_word = (d == RESERVED_BIT) ? 50 : (d == CHANNEL_ORDER) ? 7 : (d == EARLY_TLAST) ? 100 :
                          (d == MISSING_TLAST) ? 256 : 0;
            send_frame(8'h40 + d, d, defect_word, 256);
            repeat (20) @(posedge clk);
            do_reset();
            send_frame(8'h50 + d, NO_DEFECT, 0, 256);
        end

        $display("reset in the middle of a frame, then a legal frame");
        send_frame(8'h66, NO_DEFECT, 0, 120);
        do_reset();
        send_frame(8'h67, NO_DEFECT, 0, 256);
        repeat (100) @(posedge clk);

        $display("legal frames %0d (completed %0d), violations %0d, blocked checks %0d, transfers lo %0d hi %0d",
                 legal_frames, frames_ok, violations, blocked_checks, total_lo, total_hi);
        if (frames_ok != legal_frames || legal_frames != 11) begin
            top_errors++;
            $display("ERROR: expected 11 complete legal frames");
        end
        if (violations != 7 || blocked_checks != 7) begin
            top_errors++;
            $display("ERROR: expected 7 detected violations and 7 blocked requests");
        end
        if (top_errors + err_mon == 0) begin
            $display("TEST PASSED: tb_axis_input (seed %0d)", seed);
            $finish;
        end else begin
            $display("TEST FAILED: tb_axis_input with %0d errors (seed %0d)", top_errors + err_mon, seed);
            $fatal(1, "tb_axis_input failed");
        end
    end

    initial begin
        #(64'd20_000_000);
        $display("TEST FAILED: tb_axis_input watchdog expired");
        $fatal(1, "watchdog");
    end
endmodule

`default_nettype wire
