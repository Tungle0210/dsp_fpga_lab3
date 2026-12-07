// Mid Peaking biquad, f0=1 kHz, Q=0.75, Fs=48 kHz (RBJ Audio-EQ-Cookbook)
// Q5.27 signed, thu tu {b0,b1,b2,a1,a2}; mau so: 1 + a1 z^-1 + a2 z^-2
// y[n] = b0 x[n] + b1 x[n-1] + b2 x[n-2] - a1 y[n-1] - a2 y[n-2]
// gain_sel 0..8 <-> -12..+12 dB (buoc 3 dB), gain_sel=4 <-> 0 dB
function automatic logic [159:0] mid_coeff_set(input logic [3:0] sel);
    case (sel)
        4'd0: mid_coeff_set = {32'h071D20D9, 32'hF27BCF32, 32'h0684EB91, 32'hF27BCF32, 32'h05A20C6A}; // -12 dB
        4'd1: mid_coeff_set = {32'h07579360, 32'hF228AB8D, 32'h069E5456, 32'hF228AB8D, 32'h05F5E7B6}; // -9 dB
        4'd2: mid_coeff_set = {32'h07902D98, 32'hF1DF8EEF, 32'h06AF783E, 32'hF1DF8EEF, 32'h063FA5D6}; // -6 dB
        4'd3: mid_coeff_set = {32'h07C7F073, 32'hF19FA9F2, 32'h06B82784, 32'hF19FA9F2, 32'h068017F7}; // -3 dB
        4'd4: mid_coeff_set = {32'h08000000, 32'hF16820C1, 32'h06B81BD7, 32'hF16820C1, 32'h06B81BD7}; // +0 dB
        4'd5: mid_coeff_set = {32'h0839A375, 32'hF13815D1, 32'h06AEED73, 32'hF13815D1, 32'h06E890E8}; // +3 dB
        4'd6: mid_coeff_set = {32'h087647B2, 32'hF10EB1D2, 32'h069C08A4, 32'hF10EB1D2, 32'h07125056}; // +6 dB
        4'd7: mid_coeff_set = {32'h08B78434, 32'hF0EB2927, 32'h067EA34B, 32'hF0EB2927, 32'h0736277E}; // +9 dB
        4'd8: mid_coeff_set = {32'h08FF2282, 32'hF0CCBF50, 32'h0655B202, 32'hF0CCBF50, 32'h0754D485}; // +12 dB
        default: mid_coeff_set = {32'h08000000, 32'hF16820C1, 32'h06B81BD7, 32'hF16820C1, 32'h06B81BD7}; // 0 dB (an toan)
    endcase
endfunction
