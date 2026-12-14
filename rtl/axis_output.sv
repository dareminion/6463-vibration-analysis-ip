`timescale 1ns/1ps
`default_nettype none

// Result matching, band comparison and 10-word response serialization.
// One slot per band/channel; a token is placed by its own channel tag and its sink's band.
// A token aimed at an occupied slot is backpressured. Serialization starts only when all four
// slots are full and carry band 0/1, channel 0/1 and one common frame_id; a mismatched set is
// never emitted and holds the slots until reset. frame_done pulses on the final handshake.
// Response: words 0-4 channel 0, 5-9 channel 1; record offset 0 = {frame_id, channel, decision,
// 21'b0}, offsets 1-4 = E_low[31:0], E_low[47:32], E_high[31:0], E_high[47:32]; TLAST on word 9.
module axis_output (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        lo_valid,
    output logic        lo_ready,
    input  wire logic [57:0] lo_data,
    input  wire logic        hi_valid,
    output logic        hi_ready,
    input  wire logic [57:0] hi_data,
    output logic        m_axis_tvalid,
    input  wire logic        m_axis_tready,
    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tlast,
    output logic        frame_done
);
    // E token: [57:50] frame_id, [49] channel, [48] band, [47:0] energy.
    logic [57:0] tok_lo0, tok_lo1, tok_hi0, tok_hi1;
    logic        full_lo0, full_lo1, full_hi0, full_hi1;
    logic [3:0]  word_idx;

    assign lo_ready = rst_n && (lo_data[49] ? !full_lo1 : !full_lo0);
    assign hi_ready = rst_n && (hi_data[49] ? !full_hi1 : !full_hi0);

    logic       all_full, tags_ok;
    logic [7:0] fid;
    assign fid      = tok_lo0[57:50];
    assign all_full = full_lo0 && full_lo1 && full_hi0 && full_hi1;
    assign tags_ok  = (tok_lo0[49:48] == 2'b00) && (tok_lo1[49:48] == 2'b10)
                      && (tok_hi0[49:48] == 2'b01) && (tok_hi1[49:48] == 2'b11)
                      && (tok_lo1[57:50] == fid) && (tok_hi0[57:50] == fid) && (tok_hi1[57:50] == fid);

    logic [47:0] e_lo0, e_lo1, e_hi0, e_hi1;
    logic [1:0]  dec0, dec1;
    assign e_lo0 = tok_lo0[47:0];
    assign e_lo1 = tok_lo1[47:0];
    assign e_hi0 = tok_hi0[47:0];
    assign e_hi1 = tok_hi1[47:0];
    assign dec0  = (e_lo0 > e_hi0) ? 2'd1 : (e_hi0 > e_lo0) ? 2'd2 : 2'd0;
    assign dec1  = (e_lo1 > e_hi1) ? 2'd1 : (e_hi1 > e_lo1) ? 2'd2 : 2'd0;

    assign m_axis_tvalid = rst_n && all_full && tags_ok;
    assign m_axis_tlast  = (word_idx == 4'd9);
    assign frame_done    = m_axis_tvalid && m_axis_tready && m_axis_tlast;

    always_comb begin
        case (word_idx)
            4'd0:    m_axis_tdata = {fid, 1'b0, dec0, 21'd0};
            4'd1:    m_axis_tdata = e_lo0[31:0];
            4'd2:    m_axis_tdata = {16'd0, e_lo0[47:32]};
            4'd3:    m_axis_tdata = e_hi0[31:0];
            4'd4:    m_axis_tdata = {16'd0, e_hi0[47:32]};
            4'd5:    m_axis_tdata = {fid, 1'b1, dec1, 21'd0};
            4'd6:    m_axis_tdata = e_lo1[31:0];
            4'd7:    m_axis_tdata = {16'd0, e_lo1[47:32]};
            4'd8:    m_axis_tdata = e_hi1[31:0];
            default: m_axis_tdata = {16'd0, e_hi1[47:32]};
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            full_lo0 <= 1'b0;
            full_lo1 <= 1'b0;
            full_hi0 <= 1'b0;
            full_hi1 <= 1'b0;
            tok_lo0  <= '0;
            tok_lo1  <= '0;
            tok_hi0  <= '0;
            tok_hi1  <= '0;
            word_idx <= '0;
        end else begin
            if (frame_done) begin
                full_lo0 <= 1'b0;
                full_lo1 <= 1'b0;
                full_hi0 <= 1'b0;
                full_hi1 <= 1'b0;
                word_idx <= '0;
            end else if (m_axis_tvalid && m_axis_tready) begin
                word_idx <= word_idx + 4'd1;
            end
            // Slots are all full while a response is sent, so no token can land during release.
            if (lo_valid && lo_ready) begin
                if (lo_data[49]) begin
                    tok_lo1  <= lo_data;
                    full_lo1 <= 1'b1;
                end else begin
                    tok_lo0  <= lo_data;
                    full_lo0 <= 1'b1;
                end
            end
            if (hi_valid && hi_ready) begin
                if (hi_data[49]) begin
                    tok_hi1  <= hi_data;
                    full_hi1 <= 1'b1;
                end else begin
                    tok_hi0  <= hi_data;
                    full_hi0 <= 1'b1;
                end
            end
        end
    end
endmodule

`default_nettype wire
