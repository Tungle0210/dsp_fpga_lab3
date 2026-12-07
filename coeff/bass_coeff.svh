// Bass Low-Shelf biquad, f0=250 Hz, S=1, Fs=48 kHz (RBJ Audio-EQ-Cookbook)
// Q5.27 signed, thu tu {b0,b1,b2,a1,a2}; mau so: 1 + a1 z^-1 + a2 z^-2
// y[n] = b0 x[n] + b1 x[n-1] + b2 x[n-2] - a1 y[n-1] - a2 y[n-2]
// gain_sel 0..8 <-> -12..+12 dB (buoc 3 dB), gain_sel=4 <-> 0 dB
function automatic logic [159:0] bass_coeff_set(input logic [3:0] sel);
    case (sel)
        4'd0: bass_coeff_set = {32'h07DEE2FC, 32'hF0843D36, 32'h079DF035, 32'hF085D33D, 32'h077E6937}; // -12 dB
        4'd1: bass_coeff_set = {32'h07E753B0, 32'hF0799C91, 32'h07A0545F, 32'hF07AC3B7, 32'h0788CF35}; // -9 dB
        4'd2: bass_coeff_set = {32'h07EF9E84, 32'hF06FDD62, 32'h07A206E1, 32'hF0709DDB, 32'h079265DE}; // -6 dB
        4'd3: bass_coeff_set = {32'h07F7D2D3, 32'hF066EF6C, 32'h07A30A7C, 32'hF0674E75, 32'h079B3C58}; // -3 dB
        4'd4: bass_coeff_set = {32'h08000000, 32'hF05EC3E2, 32'h07A360D8, 32'hF05EC3E2, 32'h07A360D8}; // +0 dB
        4'd5: bass_coeff_set = {32'h08083591, 32'hF0574D56, 32'h07A30A83, 32'hF056EDEB, 32'h07AAE0A9}; // +3 dB
        4'd6: bass_coeff_set = {32'h0810834C, 32'hF0507FB7, 32'h07A206EF, 32'hF04FBDB1, 32'h07B1C834}; // +6 dB
        4'd7: bass_coeff_set = {32'h0818F956, 32'hF04A5049, 32'h07A05476, 32'hF0492589, 32'h07B8230D}; // +9 dB
        4'd8: bass_coeff_set = {32'h0821A854, 32'hF044B59B, 32'h079DF057, 32'hF04318E8, 32'h07BDFBF9}; // +12 dB
        default: bass_coeff_set = {32'h08000000, 32'hF05EC3E2, 32'h07A360D8, 32'hF05EC3E2, 32'h07A360D8}; // 0 dB (an toan)
    endcase
endfunction
