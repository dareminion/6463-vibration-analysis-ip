`timescale 1ns/1ps
`default_nettype none

// Per-band window energy: E[ch] = sum of y^2 over the channel's window.
// The window_end token's square is included in the emitted total, then that channel's sum restarts at zero.
module energy_accumulator #(
    parameter int BAND = 0
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        in_valid,
    output logic        in_ready,
    input  wire logic [25:0] in_data,
    output logic        out_valid,
    input  wire logic        out_ready,
    output logic [57:0] out_data
);
    localparam logic BAND_ID = (BAND != 0);

    // synthesis translate_off
    initial begin
        if (!(BAND == 0 || BAND == 1)) begin
            $display("ERROR: energy_accumulator requires BAND in {0,1} (BAND=%0d)", BAND);
            $finish;
        end
    end
    // synthesis translate_on

    // F token: [25:18] frame_id, [17] channel, [16] window_end, [15:0] signed filtered sample.
    logic [7:0]         f_fid;
    logic               f_ch, f_wend;
    logic signed [15:0] f_y;
    assign f_fid  = in_data[25:18];
    assign f_ch   = in_data[17];
    assign f_wend = in_data[16];
    assign f_y    = in_data[15:0];

    // y^2 <= 2^30 fits a 32-bit signed product; zero-extended into the 48-bit sum (max 2^37 per window).
    logic signed [31:0] square_s;
    logic [47:0]        square, total;
    logic [47:0]        sum0, sum1;
    assign square_s = f_y * f_y;
    assign square   = {16'd0, square_s};
    assign total    = (f_ch ? sum1 : sum0) + square;

    logic        out_valid_q;
    logic [57:0] out_data_q;

    // Stall upstream while an emitted E token waits; the pending token is never overwritten.
    assign in_ready  = rst_n && (!out_valid_q || out_ready);
    assign out_valid = rst_n && out_valid_q;
    assign out_data  = out_data_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            sum0        <= '0;
            sum1        <= '0;
            out_valid_q <= 1'b0;
            out_data_q  <= '0;
        end else begin
            if (out_valid_q && out_ready) out_valid_q <= 1'b0;
            if (in_valid && in_ready) begin
                if (f_wend) begin
                    out_valid_q <= 1'b1;
                    out_data_q  <= {f_fid, f_ch, BAND_ID, total};
                    if (f_ch) sum1 <= '0;
                    else      sum0 <= '0;
                end else if (f_ch) begin
                    sum1 <= total;
                end else begin
                    sum0 <= total;
                end
            end
        end
    end
endmodule

`default_nettype wire
