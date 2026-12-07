// ============================================================================
// bass_eq.sv - Bass Low-Shelf IIR biquad, f0=250 Hz, S=1
// Interface theo SPEC v1.0 (PCM24 in/out, 50 MHz, rst_n active-low).
// - sample_in/sample_out : signed PCM24 (Q1.23)
// - gain_sel 0..8        : -12..+12 dB, buoc 3 dB; 4 = 0 dB (bo loc he so b=a)
// - gain_sel > 8         : ep ve 4 (0 dB) - ghi trong qformat.md
// - Noi bo Q4.28, he so Q5.27 (coeff/bass_coeff.svh)
// - Latency 7 clk tu input_valid den output_valid (do trong testbench)
// - Khong phu thuoc module TV2/TV3.
// ============================================================================
module bass_eq (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               input_valid,
    input  logic signed [23:0] sample_in,
    input  logic        [3:0]  gain_sel,
    output logic               output_valid,
    output logic signed [23:0] sample_out
);
    `include "bass_coeff.svh"

    // ---- he so theo gain_sel (ep gain_sel>8 ve 4) ----
    logic [3:0]         sel_c;
    logic [159:0]       cs;
    logic signed [31:0] b0, b1, b2, a1, a2;
    always_comb begin
        sel_c = (gain_sel > 4'd8) ? 4'd4 : gain_sel;
        cs    = bass_coeff_set(sel_c);
        {b0, b1, b2, a1, a2} = cs;
    end

    // ---- PCM24 (Q1.23) -> Q4.28 : sign-extend 3 bit, them 5 bit 0 ----
    logic signed [31:0] x_q428, y_q428;
    assign x_q428 = {{3{sample_in[23]}}, sample_in, 5'b00000};

    biquad_df1 u_biquad (
        .clk(clk), .rst_n(rst_n), .in_valid(input_valid),
        .x_in(x_q428),
        .b0(b0), .b1(b1), .b2(b2), .a1(a1), .a2(a2),
        .out_valid(output_valid), .y_out(y_q428)
    );

    // ---- Q4.28 -> PCM24 : (y + 16) >>> 5, saturate [-2^23, 2^23-1] ----
    logic signed [32:0] y_r;
    always_comb begin
        y_r = ($signed({y_q428[31], y_q428}) + 33'sd16) >>> 5;
        if (y_r > 33'sd8388607)
            sample_out = 24'sh7FFFFF;
        else if (y_r < -33'sd8388608)
            sample_out = 24'sh800000;
        else
            sample_out = y_r[23:0];
    end
endmodule
