// One-in-flight Bass -> Mid -> Treble. Accept only when !busy.
// Gains and bypass belong to the accepted sample, not to its completion time.
// Rejected input_valid sets sticky overrun; reset cancels an in-flight sample.
module equalizer_chain (
    input logic clk, rst_n,
    input logic input_valid,
    input logic signed [23:0] sample_in,
    input logic [3:0] gain_bass, gain_mid, gain_treble,
    input logic bypass,
    output logic busy, overrun,
    output logic output_valid,
    output logic signed [23:0] sample_out
);
    logic start;
    logic signed [23:0] raw_sample, bass_sample, mid_sample, treble_sample;
    logic [3:0] bass_sel, mid_sel, treble_sel;
    logic bypass_sample, bass_valid, mid_valid, treble_valid;

    bass_eq u_bass(.clk(clk), .rst_n(rst_n), .input_valid(start),
        .sample_in(raw_sample), .gain_sel(bass_sel),
        .output_valid(bass_valid), .sample_out(bass_sample));
    mid_eq u_mid(.clk(clk), .rst_n(rst_n), .input_valid(bass_valid),
        .sample_in(bass_sample), .gain_sel(mid_sel),
        .output_valid(mid_valid), .sample_out(mid_sample));
    treble_eq u_treble(.clk(clk), .rst_n(rst_n), .input_valid(mid_valid),
        .sample_in(mid_sample), .gain_sel(treble_sel),
        .output_valid(treble_valid), .sample_out(treble_sample));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            start <= 0; busy <= 0; overrun <= 0; output_valid <= 0;
            raw_sample <= 0; sample_out <= 0; bypass_sample <= 0;
            bass_sel <= 4; mid_sel <= 4; treble_sel <= 4;
        end else begin
            start <= 0;
            output_valid <= 0;
            if (input_valid) begin
                if (busy) overrun <= 1;
                else begin
                    raw_sample <= sample_in;
                    bypass_sample <= bypass;
                    bass_sel <= gain_bass;
                    mid_sel <= gain_mid;
                    treble_sel <= gain_treble;
                    start <= 1;
                    busy <= 1;
                end
            end
            if (treble_valid) begin
                sample_out <= bypass_sample ? raw_sample : treble_sample;
                output_valid <= 1;
                busy <= 0;
            end
        end
    end
endmodule
