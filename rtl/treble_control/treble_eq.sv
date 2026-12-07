`timescale 1ns/1ps

module treble_eq (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               input_valid,
    input  logic signed [23:0] sample_in,
    input  logic [3:0]         gain_sel,
    output logic               output_valid,
    output logic signed [23:0] sample_out
);
    logic signed [31:0] b0, b1, b2, a1, a2;

    // Q5.27, B0/B1/B2/A1/A2 from docs/COEFFICIENTS_Q5_27.md.
    // The default includes selector 4 (unity) and invalid selectors 9..15.
    always_comb begin
        case (gain_sel)
            4'd0: {b0,b1,b2,a1,a2} = 160'h02960E41_FD5C2607_00EFCF17_F42C8195_04B581CA;
            4'd1: {b0,b1,b2,a1,a2} = 160'h036D052D_FC42C086_01569CF6_F4878CD6_047ED5D3;
            4'd2: {b0,b1,b2,a1,a2} = 160'h048AE98C_FABD31F5_01E7E5C6_F4E97D1A_0446842D;
            4'd3: {b0,b1,b2,a1,a2} = 160'h06070161_F8A441E5_02B435E3_F552A518_040CD411;
            4'd5: {b0,b1,b2,a1,a2} = 160'h0A9E44EA_F1D412A0_05602956_F63BBF11_0396C1CF;
            4'd6: {b0,b1,b2,a1,a2} = 160'h0E16B969_EC791C0B_07878C52_F6BC25C8_035B3BFD;
            4'd7: {b0,b1,b2,a1,a2} = 160'h12AE72D1_E536DC7A_0A7F6849_F744A75F_03201035;
            4'd8: {b0,b1,b2,a1,a2} = 160'h18BF4617_DB6AC3B9_0E911C1B_F7D55301_02E5D2EA;
            default: {b0,b1,b2,a1,a2} = 160'h08000000_F5C35013_03D21BE3_F5C35013_03D21BE3;
        endcase
    end

    logic signed [31:0] x0, x1, x2, y1, y2;
    logic signed [31:0] a1_products, a2_products, a1_sum, a2_sum;
    logic signed [63:0] product0, product1, product2, feedback1, feedback2;
    logic signed [66:0] feedforward, accumulator, scaled_state;
    logic signed [31:0] next_state, pcm_rounded;
    logic products_valid, sum_valid, state_valid;

    assign x0 = {{3{sample_in[23]}}, sample_in, 5'b0}; // PCM24 (Q1.23) to Q4.28.
    assign feedback1 = a1_sum * y1;
    assign feedback2 = a2_sum * y2;
    assign accumulator = feedforward - extend_product(feedback1) - extend_product(feedback2);

    function automatic logic signed [66:0] extend_product(input logic signed [63:0] product);
        return {{3{product[63]}}, product};
    endfunction

    // Floor with an arithmetic shift, then use the discarded bits for ties-to-even.
    assign scaled_state = (accumulator >>> 27) +
        ((accumulator[26] && ((|accumulator[25:0]) || accumulator[27])) ? 67'sd1 : 67'sd0);
    assign next_state = (scaled_state > 67'sd2147483647) ? 32'sh7fff_ffff :
                        (scaled_state < -67'sd2147483648) ? 32'sh8000_0000 :
                        scaled_state[31:0];

    assign pcm_rounded = (y1 >>> 5) +
        ((y1[4] && ((|y1[3:0]) || y1[5])) ? 32'sd1 : 32'sd0);

    // Each input is accepted at edge N. Output is valid after edge N+3.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            x1 <= '0;
            x2 <= '0;
            y1 <= '0;
            y2 <= '0;
            product0 <= '0;
            product1 <= '0;
            product2 <= '0;
            a1_products <= '0;
            a2_products <= '0;
            feedforward <= '0;
            a1_sum <= '0;
            a2_sum <= '0;
            products_valid <= 1'b0;
            sum_valid <= 1'b0;
            state_valid <= 1'b0;
            output_valid <= 1'b0;
            sample_out <= '0;
        end else begin
            products_valid <= input_valid;
            sum_valid <= products_valid;
            state_valid <= sum_valid;
            output_valid <= state_valid;

            if (input_valid) begin
                product0 <= b0 * x0;
                product1 <= b1 * x1;
                product2 <= b2 * x2;
                a1_products <= a1;
                a2_products <= a2;
                x1 <= x0;
                x2 <= x1;
            end

            if (products_valid) begin
                feedforward <= extend_product(product0) + extend_product(product1) +
                               extend_product(product2);
                a1_sum <= a1_products;
                a2_sum <= a2_products;
            end

            if (sum_valid) begin
                y1 <= next_state;
                y2 <= y1;
            end

            if (state_valid) begin
                if (pcm_rounded > 32'sd8388607)
                    sample_out <= 24'sh7f_ffff;
                else if (pcm_rounded < -32'sd8388608)
                    sample_out <= 24'sh80_0000;
                else
                    sample_out <= pcm_rounded[23:0];
            end
        end
    end
endmodule
