// DE10-Standard WM8731 slave: FPGA provides MCLK=12.288MHz,
// BCLK=3.072MHz and LRCLK=48kHz, serial data 24-bit left justified after
// exactly one I2S dummy BCLK; 32 BCLK slots per channel.
// ADC sampled on rising BCLK, DAC data changes on falling BCLK.
module wm8731_stereo_i2s (
    input wire clk_audio,
    input wire rst_n,
    input wire signed [23:0] next_left,
    input wire signed [23:0] next_right,
    input wire aud_adcdat,
    output wire aud_bclk,
    output wire aud_adclrck,
    output wire aud_daclrck,
    output reg  aud_dacdat,
    output reg  frame_valid,
    output reg signed [23:0] frame_left,
    output reg signed [23:0] frame_right
);
    reg [1:0] bclk_div;
    reg [5:0] slot_pos;
    reg channel; // 0 left, 1 right
    reg primed;
    reg signed [23:0] adc_left_shift, adc_right_shift;
    reg signed [23:0] dac_left_hold, dac_right_hold;

    assign aud_bclk = bclk_div[1];
    assign aud_adclrck = channel;
    assign aud_daclrck = channel;

    always @(posedge clk_audio or negedge rst_n) begin
        if (!rst_n) begin
            bclk_div <= 2'd0;
            slot_pos <= 6'd31;
            channel <= 1'b1;
            primed <= 1'b0;
            adc_left_shift <= 24'sd0;
            adc_right_shift <= 24'sd0;
            dac_left_hold <= 24'sd0;
            dac_right_hold <= 24'sd0;
            frame_left <= 24'sd0;
            frame_right <= 24'sd0;
            frame_valid <= 1'b0;
            aud_dacdat <= 1'b0;
        end else begin
            bclk_div <= bclk_div + 2'd1;
            frame_valid <= 1'b0;
            // Rising BCLK occurs when divider is 2'b01 before clk edge.
            if (bclk_div == 2'b01) begin
                if (slot_pos >= 6'd1 && slot_pos <= 6'd24) begin
                    if (!channel)
                        adc_left_shift[24-slot_pos] <= aud_adcdat;
                    else
                        adc_right_shift[24-slot_pos] <= aud_adcdat;
                end
            end
            // Falling BCLK and new serial bit launch.
            if (bclk_div == 2'b11) begin
                if (slot_pos == 6'd31) begin
                    slot_pos <= 6'd0;
                    channel <= ~channel;
                    aud_dacdat <= 1'b0; // I2S delay bit at LRCLK transition
                    if (channel) begin
                        // End of right slot => beginning of next stereo frame.
                        if (primed) begin
                            frame_left <= adc_left_shift;
                            frame_right <= adc_right_shift;
                            frame_valid <= 1'b1;
                        end
                        primed <= 1'b1;
                        dac_left_hold <= next_left;
                        dac_right_hold <= next_right;
                    end
                end else begin
                    slot_pos <= slot_pos + 6'd1;
                    if (slot_pos < 6'd24) begin
                        // slot_pos was previous bit position, new one is +1.
                        if (!channel)
                            aud_dacdat <= dac_left_hold[23-slot_pos];
                        else
                            aud_dacdat <= dac_right_hold[23-slot_pos];
                    end else
                        aud_dacdat <= 1'b0;
                end
            end
        end
    end
endmodule
