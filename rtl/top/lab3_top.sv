// Audio transport inherited from the supplied Lab 2 source; mono ADC Left,
// identical DAC L/R. No rounded system-clock sample divider is used.
module lab3_top #(
    parameter integer DEBOUNCE_CYCLES = 1_000_000
) (
    input wire CLOCK_50,
    input wire [3:0] KEY,
    input wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire AUD_XCK, AUD_BCLK, AUD_DACLRCK, AUD_ADCLRCK,
    input wire AUD_ADCDAT,
    output wire AUD_DACDAT, FPGA_I2C_SCLK,
    inout wire FPGA_I2C_SDAT
);
    wire audio_clk, pll_locked, pll_locked_sys, rst_sys, rst_audio;
    wire codec_done, codec_error;
    wire running = rst_sys && codec_done && !codec_error;
    wire ready_audio;
    wire [1:0] selected_band;
    wire [3:0] gain_bass, gain_mid, gain_treble;
    wire bypass;
    wire signed [23:0] rx_left, rx_right, eq_out;
    wire rx_frame_valid, rx_dst_valid, rx_busy, rx_overrun;
    wire tx_dst_valid, tx_busy, tx_overrun, eq_valid, eq_busy, eq_overrun;
    wire [47:0] rx_dst_data, tx_dst_data;
    logic signed [23:0] tx_audio_left, tx_audio_right;
    logic [47:0] tx_pending_data;
    logic tx_pending, tx_queue_overrun;
    wire tx_send = tx_pending && !tx_busy && running;
    wire rx_audio_overrun_sys;
    logic rx_blocked, tx_fresh, tx_started, tx_underrun;
    logic [3:0] selected_gain;

    audio_pll u_audio_pll(.refclk(CLOCK_50), .rst(~KEY[0]),
        .clk_12m288(audio_clk), .locked(pll_locked));
    assign AUD_XCK = audio_clk;
    sync_bus_2ff #(.WIDTH(1), .RESET_VALUE(1'b0)) u_lock_sync(
        .clk(CLOCK_50), .rst_n(KEY[0]), .async_in(pll_locked), .sync_out(pll_locked_sys));
    // Use the same asynchronous reset event at both mailbox ends. Release is
    // synchronized locally; loss of PLL lock cancels both toggles and payloads.
    reset_sync u_reset_sys(.clk(CLOCK_50), .async_rst_n(KEY[0] & pll_locked), .rst_n(rst_sys));
    reset_sync u_reset_audio(.clk(audio_clk), .async_rst_n(KEY[0] & pll_locked), .rst_n(rst_audio));
    wm8731_config_lab2 u_cfg(.clk(CLOCK_50), .rst_n(rst_sys),
        .i2c_scl(FPGA_I2C_SCLK), .i2c_sda(FPGA_I2C_SDAT),
        .config_done(codec_done), .config_error(codec_error));
    sync_bus_2ff #(.WIDTH(1), .RESET_VALUE(1'b0)) u_ready_sync(
        .clk(audio_clk), .rst_n(rst_audio), .async_in(running), .sync_out(ready_audio));
    sync_bus_2ff #(.WIDTH(2), .RESET_VALUE(2'b11)) u_sw_sync(
        .clk(CLOCK_50), .rst_n(rst_sys), .async_in(SW[1:0]), .sync_out(selected_band));
    gain_controller #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_control(
        .clk(CLOCK_50), .rst_n(rst_sys), .sw(SW[1:0]), .key_n(KEY[3:1]),
        .gain_bass(gain_bass), .gain_mid(gain_mid), .gain_treble(gain_treble), .bypass(bypass));
    wm8731_stereo_i2s u_serial(.clk_audio(audio_clk), .rst_n(rst_audio),
        .next_left(ready_audio ? tx_audio_left : 24'sd0),
        .next_right(ready_audio ? tx_audio_right : 24'sd0),
        .aud_adcdat(AUD_ADCDAT), .aud_bclk(AUD_BCLK), .aud_adclrck(AUD_ADCLRCK),
        .aud_daclrck(AUD_DACLRCK), .aud_dacdat(AUD_DACDAT),
        .frame_valid(rx_frame_valid), .frame_left(rx_left), .frame_right(rx_right));
    cdc_mailbox #(.WIDTH(48)) u_rx_mailbox(
        .src_clk(audio_clk), .src_rst_n(rst_audio),
        .src_valid(rx_frame_valid && ready_audio && !rx_busy), .src_data({rx_left,rx_right}),
        .src_busy(rx_busy), .src_overrun(rx_overrun),
        .dst_clk(CLOCK_50), .dst_rst_n(rst_sys), .dst_valid(rx_dst_valid), .dst_data(rx_dst_data));
    equalizer_chain u_eq(.clk(CLOCK_50), .rst_n(running),
        .input_valid(rx_dst_valid && running), .sample_in(rx_dst_data[47:24]),
        .gain_bass(gain_bass), .gain_mid(gain_mid), .gain_treble(gain_treble), .bypass(bypass),
        .busy(eq_busy), .overrun(eq_overrun), .output_valid(eq_valid), .sample_out(eq_out));

    // A holding register waits for mailbox readiness. A second result without
    // room is a real overrun, never an unreported overwrite of an older sample.
    always_ff @(posedge CLOCK_50 or negedge rst_sys) begin
        if (!rst_sys) begin
            tx_pending <= 0; tx_pending_data <= 0; tx_queue_overrun <= 0;
        end else if (!running) begin
            tx_pending <= 0;
        end else begin
            if (tx_send) tx_pending <= 0;
            if (eq_valid) begin
                if (tx_pending && !tx_send) tx_queue_overrun <= 1;
                else begin tx_pending_data <= {eq_out,eq_out}; tx_pending <= 1; end
            end
        end
    end
    cdc_mailbox #(.WIDTH(48)) u_tx_mailbox(
        .src_clk(CLOCK_50), .src_rst_n(rst_sys), .src_valid(tx_send), .src_data(tx_pending_data),
        .src_busy(tx_busy), .src_overrun(tx_overrun),
        .dst_clk(audio_clk), .dst_rst_n(rst_audio), .dst_valid(tx_dst_valid), .dst_data(tx_dst_data));
    always_ff @(posedge audio_clk or negedge rst_audio) begin
        if (!rst_audio) begin tx_audio_left <= 0; tx_audio_right <= 0; end
        else if (!ready_audio) begin tx_audio_left <= 0; tx_audio_right <= 0; end
        else if (tx_dst_valid) begin
            tx_audio_left <= tx_dst_data[47:24]; tx_audio_right <= tx_dst_data[23:0];
        end
    end
    // Diagnostics at the audio frame boundary. Serial TX loads next_left/right
    // one audio edge before frame_valid is observed here. Normal processing
    // delivers a fresh result well before that boundary (checked in the TB).
    always_ff @(posedge audio_clk or negedge rst_audio) begin
        if (!rst_audio) begin
            rx_blocked <= 0; tx_fresh <= 0; tx_started <= 0; tx_underrun <= 0;
        end else if (!ready_audio) begin
            tx_fresh <= 0; tx_started <= 0;
        end else begin
            if (rx_frame_valid && rx_busy) rx_blocked <= 1;
            if (rx_frame_valid) begin
                if (tx_started && !tx_fresh) tx_underrun <= 1;
                tx_fresh <= 0;
            end
            if (tx_dst_valid) begin tx_fresh <= 1; tx_started <= 1; end
        end
    end
    sync_bus_2ff #(.WIDTH(1), .RESET_VALUE(1'b0)) u_overrun_sync(
        .clk(CLOCK_50), .rst_n(rst_sys), .async_in(rx_overrun | rx_blocked | tx_underrun), .sync_out(rx_audio_overrun_sys));
    always_comb begin
        case (selected_band)
            0: selected_gain = gain_bass;
            1: selected_gain = gain_mid;
            2: selected_gain = gain_treble;
            default: selected_gain = 4'hf;
        endcase
    end
    assign LEDR[3:0] = selected_gain;
    assign LEDR[4] = bypass;
    assign LEDR[5] = rx_audio_overrun_sys | tx_overrun | tx_queue_overrun | eq_overrun;
    assign LEDR[6] = codec_error;
    assign LEDR[7] = selected_band == 2'b11;
    assign LEDR[8] = running;
    assign LEDR[9] = pll_locked_sys;
endmodule
