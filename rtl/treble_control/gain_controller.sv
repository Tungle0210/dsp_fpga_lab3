`timescale 1ns/1ps

module gain_controller #(
    parameter integer DEBOUNCE_CYCLES = 1_000_000
) (
    input  logic       clk,
    input  logic       rst_n,   // KEY[0], conditioned by the top level.
    input  logic [1:0] sw,
    input  logic [3:1] key_n,
    output logic [3:0] gain_bass,
    output logic [3:0] gain_mid,
    output logic [3:0] gain_treble,
    output logic       bypass
);
    localparam integer COUNT_WIDTH = DEBOUNCE_CYCLES <= 1 ? 1 : $clog2(DEBOUNCE_CYCLES);
    localparam logic [COUNT_WIDTH-1:0] LAST_COUNT = DEBOUNCE_CYCLES - 1;

    logic [1:0] sw_meta, sw_sync;
    logic [3:1] key_meta, key_sync, key_stable, press;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sw_meta <= 2'b11;
            sw_sync <= 2'b11;
            key_meta <= '1;
            key_sync <= '1;
        end else begin
            sw_meta <= sw;
            sw_sync <= sw_meta;
            key_meta <= key_n;
            key_sync <= key_meta;
        end
    end

    // Two-flop synchronization and a stable-time counter follow Lab 1's debounce
    // pattern. Both press and release are filtered, but only a press emits a pulse.
    genvar key;
    generate
    for (key = 1; key <= 3; key = key + 1) begin : debounce_key
        logic [COUNT_WIDTH-1:0] count;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                key_stable[key] <= 1'b1;
                press[key] <= 1'b0;
                count <= '0;
            end else begin
                press[key] <= 1'b0;
                if (key_sync[key] == key_stable[key]) begin
                    count <= '0;
                end else if (count == LAST_COUNT) begin
                    key_stable[key] <= key_sync[key];
                    press[key] <= !key_sync[key];
                    count <= '0;
                end else begin
                    count <= count + 1'b1;
                end
            end
        end
    end

    endgenerate

    function automatic logic [3:0] step_gain(input logic [3:0] level, input logic up);
        if (up)
            return level == 4'd8 ? level : level + 4'd1;
        return level == 4'd0 ? level : level - 4'd1;
    endfunction

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gain_bass <= 4'd4;
            gain_mid <= 4'd4;
            gain_treble <= 4'd4;
            bypass <= 1'b0;
        end else begin
            if (press[3])
                bypass <= !bypass;
            if (press[1] ^ press[2]) begin
                case (sw_sync)
                    2'b00: gain_bass <= step_gain(gain_bass, press[1]);
                    2'b01: gain_mid <= step_gain(gain_mid, press[1]);
                    2'b10: gain_treble <= step_gain(gain_treble, press[1]);
                    default: begin end
                endcase
            end
        end
    end
endmodule
