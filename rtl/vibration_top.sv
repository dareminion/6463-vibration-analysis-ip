`timescale 1ns/1ps
`default_nettype none

// Two-channel, two-band vibration analysis accelerator.
//   s_axis -> axis_input -+-> stream_fifo (lo) -> fir_engine BAND 0 -> energy_accumulator BAND 0 -+-> axis_output -> m_axis
//                         +-> stream_fifo (hi) -> fir_engine BAND 1 -> energy_accumulator BAND 1 -+
// frame_done from axis_output gates the next header in axis_input; protocol_error comes from axis_input.
module vibration_top #(
    parameter int LANES      = 4,
    parameter int FIFO_DEPTH = 4
) (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  wire logic [31:0] s_axis_tdata,
    input  wire logic        s_axis_tlast,
    output logic        m_axis_tvalid,
    input  wire logic        m_axis_tready,
    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tlast,
    output logic        protocol_error
);
    logic        dec_lo_valid, dec_lo_ready, dec_hi_valid, dec_hi_ready;
    logic [26:0] dec_lo_data, dec_hi_data;
    logic        fir_lo_in_valid, fir_lo_in_ready, fir_hi_in_valid, fir_hi_in_ready;
    logic [26:0] fir_lo_in_data, fir_hi_in_data;
    logic        acc_lo_in_valid, acc_lo_in_ready, acc_hi_in_valid, acc_hi_in_ready;
    logic [25:0] acc_lo_in_data, acc_hi_in_data;
    logic        fmt_lo_valid, fmt_lo_ready, fmt_hi_valid, fmt_hi_ready;
    logic [57:0] fmt_lo_data, fmt_hi_data;
    logic        frame_done;

    axis_input u_input (
        .clk(clk), .rst_n(rst_n),
        .s_axis_tvalid(s_axis_tvalid), .s_axis_tready(s_axis_tready),
        .s_axis_tdata(s_axis_tdata), .s_axis_tlast(s_axis_tlast),
        .lo_valid(dec_lo_valid), .lo_ready(dec_lo_ready), .lo_data(dec_lo_data),
        .hi_valid(dec_hi_valid), .hi_ready(dec_hi_ready), .hi_data(dec_hi_data),
        .frame_done(frame_done), .protocol_error(protocol_error)
    );

    stream_fifo #(.WIDTH(27), .DEPTH(FIFO_DEPTH)) u_fifo_lo (
        .clk(clk), .rst_n(rst_n),
        .in_valid(dec_lo_valid), .in_ready(dec_lo_ready), .in_data(dec_lo_data),
        .out_valid(fir_lo_in_valid), .out_ready(fir_lo_in_ready), .out_data(fir_lo_in_data)
    );

    stream_fifo #(.WIDTH(27), .DEPTH(FIFO_DEPTH)) u_fifo_hi (
        .clk(clk), .rst_n(rst_n),
        .in_valid(dec_hi_valid), .in_ready(dec_hi_ready), .in_data(dec_hi_data),
        .out_valid(fir_hi_in_valid), .out_ready(fir_hi_in_ready), .out_data(fir_hi_in_data)
    );

    fir_engine #(.BAND(0), .LANES(LANES)) u_fir_lo (
        .clk(clk), .rst_n(rst_n),
        .in_valid(fir_lo_in_valid), .in_ready(fir_lo_in_ready), .in_data(fir_lo_in_data),
        .out_valid(acc_lo_in_valid), .out_ready(acc_lo_in_ready), .out_data(acc_lo_in_data)
    );

    fir_engine #(.BAND(1), .LANES(LANES)) u_fir_hi (
        .clk(clk), .rst_n(rst_n),
        .in_valid(fir_hi_in_valid), .in_ready(fir_hi_in_ready), .in_data(fir_hi_in_data),
        .out_valid(acc_hi_in_valid), .out_ready(acc_hi_in_ready), .out_data(acc_hi_in_data)
    );

    energy_accumulator #(.BAND(0)) u_acc_lo (
        .clk(clk), .rst_n(rst_n),
        .in_valid(acc_lo_in_valid), .in_ready(acc_lo_in_ready), .in_data(acc_lo_in_data),
        .out_valid(fmt_lo_valid), .out_ready(fmt_lo_ready), .out_data(fmt_lo_data)
    );

    energy_accumulator #(.BAND(1)) u_acc_hi (
        .clk(clk), .rst_n(rst_n),
        .in_valid(acc_hi_in_valid), .in_ready(acc_hi_in_ready), .in_data(acc_hi_in_data),
        .out_valid(fmt_hi_valid), .out_ready(fmt_hi_ready), .out_data(fmt_hi_data)
    );

    axis_output u_output (
        .clk(clk), .rst_n(rst_n),
        .lo_valid(fmt_lo_valid), .lo_ready(fmt_lo_ready), .lo_data(fmt_lo_data),
        .hi_valid(fmt_hi_valid), .hi_ready(fmt_hi_ready), .hi_data(fmt_hi_data),
        .m_axis_tvalid(m_axis_tvalid), .m_axis_tready(m_axis_tready),
        .m_axis_tdata(m_axis_tdata), .m_axis_tlast(m_axis_tlast),
        .frame_done(frame_done)
    );
endmodule

`default_nettype wire
