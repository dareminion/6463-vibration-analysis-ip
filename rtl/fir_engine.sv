`timescale 1ns/1ps
`default_nettype none

// Single-band 16-tap FIR with two independent channel histories.
// Consumes one S token, emits one F token. LANES taps are multiplied in parallel per group, so a
// sample needs GROUPS = 16/LANES product groups. Schedule per sample (no output stall):
//   accept (history update) -> GROUPS product-register cycles -> last accumulate -> output load,
// giving GROUPS + 2 cycles between accepted samples (18, 6, 3 for LANES = 1, 4, 16).
// Taps come from low.mem / high.mem staged into the simulation or synthesis working directory.
module fir_engine #(
    parameter int BAND  = 0,
    parameter int LANES = 4
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        in_valid,
    output logic        in_ready,
    input  wire logic [26:0] in_data,
    output logic        out_valid,
    input  wire logic        out_ready,
    output logic [25:0] out_data
);
    localparam int NTAPS  = 16;
    localparam int GROUPS = NTAPS / LANES;
    localparam int GW     = (GROUPS > 1) ? $clog2(GROUPS) : 1;
    localparam logic [GW-1:0] LAST_GROUP = GROUPS - 1;

    // synthesis translate_off
    initial begin
        if (!(LANES == 1 || LANES == 4 || LANES == 16) || !(BAND == 0 || BAND == 1)) begin
            $display("ERROR: fir_engine requires LANES in {1,4,16} and BAND in {0,1} (LANES=%0d BAND=%0d)",
                     LANES, BAND);
            $finish;
        end
    end
    // synthesis translate_on

    // Coefficient ROM, tap 0 multiplies the newest sample.
    logic [15:0] taps [0:NTAPS-1];
    if (BAND == 0) begin : g_low_taps
        initial $readmemh("low.mem", taps);
    end else begin : g_high_taps
        initial $readmemh("high.mem", taps);
    end

    // S token fields: [26:19] frame_id, [18] channel, [17] start_of_frame, [16] window_end, [15:0] sample.
    logic [7:0]  s_fid;
    logic        s_ch, s_sof, s_wend;
    logic [15:0] s_sample;
    assign s_fid    = in_data[26:19];
    assign s_ch     = in_data[18];
    assign s_sof    = in_data[17];
    assign s_wend   = in_data[16];
    assign s_sample = in_data[15:0];

    // Delay lines: element k (k = 0 newest) occupies bits [16k +: 16].
    logic [16*NTAPS-1:0] hist0, hist1;

    logic               busy;        // sample accepted, output register not yet loaded
    logic               issuing;     // product groups remain to be issued
    logic [GW-1:0]      grp;         // group multiplied this cycle
    logic               prod_valid;  // prod_q holds a group's products
    logic               prod_last;   // ... and it is the final group
    logic               acc_done;    // acc holds the complete 40-bit sum
    logic signed [39:0] acc;
    logic [7:0]         cur_fid;
    logic               cur_ch, cur_wend;
    logic               out_valid_q;
    logic [25:0]        out_data_q;

    function automatic logic [3:0] tap_index(input logic [GW-1:0] g, input int lane);
        logic [31:0] i;
        i = g * LANES + lane;
        return i[3:0];
    endfunction

    // Q(A) = clip(sign(A) * floor((|A| + 16384) / 32768)), widened to 41 bits before the magnitude.
    function automatic logic [15:0] q15(input logic [39:0] a);
        logic [40:0] wide, mag, rnd;
        wide = {a[39], a};
        mag  = a[39] ? (~wide + 41'd1) : wide;
        rnd  = (mag + 41'd16384) >> 15;
        if (!a[39]) q15 = (rnd > 41'd32767) ? 16'h7fff : rnd[15:0];
        else        q15 = (rnd > 41'd32768) ? 16'h8000 : (~rnd[15:0] + 16'd1);
    endfunction

    logic [16*NTAPS-1:0] hist_cur;
    assign hist_cur = cur_ch ? hist1 : hist0;

    wire  [32*LANES-1:0] prod_c;
    logic [32*LANES-1:0] prod_q;

    for (genvar l = 0; l < LANES; l++) begin : g_lane
        logic [3:0]         idx;
        logic signed [15:0] coef, samp;
        assign idx  = tap_index(grp, l);
        assign coef = taps[idx];
        assign samp = hist_cur[16*idx +: 16];
        assign prod_c[32*l +: 32] = coef * samp;
    end

    // Balanced adder tree in heap layout: node n = node 2n + node 2n+1, leaves at LANES..2*LANES-1.
    logic [40*2*LANES-1:0] tree;
    logic signed [39:0]    group_sum;
    always_comb begin
        tree = '0;
        for (int l = 0; l < LANES; l++)
            tree[40*(LANES + l) +: 40] = {{8{prod_q[32*l + 31]}}, prod_q[32*l +: 32]};
        for (int n = LANES - 1; n >= 1; n--)
            tree[40*n +: 40] = tree[40*(2*n) +: 40] + tree[40*(2*n + 1) +: 40];
    end
    assign group_sum = tree[40 +: 40];

    // in_ready must not depend on out_ready: an early accept is allowed only into an empty output register.
    logic in_fire, out_fire, finish;
    assign finish    = acc_done && (!out_valid_q || out_ready);
    assign in_ready  = rst_n && (!busy || (acc_done && !out_valid_q));
    assign in_fire   = in_valid && in_ready;
    assign out_valid = rst_n && out_valid_q;
    assign out_fire  = out_valid && out_ready;
    assign out_data  = out_data_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            hist0       <= '0;
            hist1       <= '0;
            busy        <= 1'b0;
            issuing     <= 1'b0;
            grp         <= '0;
            prod_valid  <= 1'b0;
            prod_last   <= 1'b0;
            prod_q      <= '0;
            acc         <= '0;
            acc_done    <= 1'b0;
            cur_fid     <= '0;
            cur_ch      <= 1'b0;
            cur_wend    <= 1'b0;
            out_valid_q <= 1'b0;
            out_data_q  <= '0;
        end else begin
            if (finish) begin
                out_valid_q <= 1'b1;
                out_data_q  <= {cur_fid, cur_ch, cur_wend, q15(acc)};
                acc_done    <= 1'b0;
                busy        <= 1'b0;
            end else if (out_fire) begin
                out_valid_q <= 1'b0;
            end

            if (prod_valid) begin
                acc <= acc + group_sum;
                if (prod_last) acc_done <= 1'b1;
            end

            prod_valid <= issuing;
            prod_last  <= issuing && (grp == LAST_GROUP);
            if (issuing) begin
                prod_q <= prod_c;
                if (grp == LAST_GROUP) issuing <= 1'b0;
                else                   grp     <= grp + 1'b1;
            end

            // in_fire must stay last: it overrides the busy/acc updates of a finishing sample.
            if (in_fire) begin
                busy     <= 1'b1;
                issuing  <= 1'b1;
                grp      <= '0;
                acc      <= '0;
                cur_fid  <= s_fid;
                cur_ch   <= s_ch;
                cur_wend <= s_wend;
                if (s_sof) begin
                    if (s_ch) begin
                        hist0 <= '0;
                        hist1 <= {{16*(NTAPS-1){1'b0}}, s_sample};
                    end else begin
                        hist0 <= {{16*(NTAPS-1){1'b0}}, s_sample};
                        hist1 <= '0;
                    end
                end else if (s_ch) begin
                    hist1 <= {hist1[16*(NTAPS-1)-1:0], s_sample};
                end else begin
                    hist0 <= {hist0[16*(NTAPS-1)-1:0], s_sample};
                end
            end
        end
    end
endmodule

`default_nettype wire
