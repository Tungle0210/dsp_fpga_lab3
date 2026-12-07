`timescale 1ns/1ps

module tb_gain_controller;
    localparam int DEBOUNCE_CYCLES = 4;
    localparam logic [3:1] RELEASED = 3'b111;
    localparam logic [3:1] UP = 3'b110;
    localparam logic [3:1] DOWN = 3'b101;
    localparam logic [3:1] BYPASS_KEY = 3'b011;

    logic clk = 0;
    logic rst_n = 0;
    logic [1:0] sw = 2'b11;
    logic [3:1] key_n = RELEASED;
    logic [3:0] gain_bass, gain_mid, gain_treble;
    logic bypass;
    int state_checks = 0;

    gain_controller #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) dut (.*);
    always #10 clk = ~clk;

    task automatic expect_state(
        input int bass, input int mid, input int treble, input bit expected_bypass
    );
        state_checks++;
        if ({gain_bass, gain_mid, gain_treble, bypass} !==
            {4'(bass), 4'(mid), 4'(treble), expected_bypass})
            $fatal(1, "FAIL at %0t: gain/bypass expected %0d/%0d/%0d/%b, got %0d/%0d/%0d/%b",
                   $time, bass, mid, treble, expected_bypass,
                   gain_bass, gain_mid, gain_treble, bypass);
    endtask

    task automatic apply_keys(input logic [3:1] keys, input int cycles);
        @(negedge clk);
        key_n = keys;
        repeat (cycles) @(posedge clk);
        #1;
    endtask

    task automatic button(input logic [3:1] keys);
        apply_keys(keys, DEBOUNCE_CYCLES + 3);
        apply_keys(RELEASED, DEBOUNCE_CYCLES + 3);
    endtask

    task automatic select_band(input logic [1:0] band);
        @(negedge clk);
        sw = band;
        repeat (3) @(posedge clk);
        #1;
    endtask

    task automatic reset_controller;
        @(negedge clk);
        rst_n = 0;
        key_n = RELEASED;
        #1;
        expect_state(4, 4, 4, 0);
        @(negedge clk);
        rst_n = 1;
    endtask

    initial begin
        $dumpfile("tv2_gain.vcd");
        $dumpvars(1, tb_gain_controller);
        $dumpvars(1, dut);

        reset_controller();
        select_band(2'b00);
        apply_keys(UP, 2);
        apply_keys(RELEASED, 2);
        apply_keys(UP, 1);
        apply_keys(RELEASED, DEBOUNCE_CYCLES + 3);
        expect_state(4, 4, 4, 0);

        apply_keys(UP, DEBOUNCE_CYCLES + 2);
        expect_state(4, 4, 4, 0);
        @(posedge clk);
        #1;
        expect_state(5, 4, 4, 0);
        repeat (30) begin
            @(posedge clk);
            #1;
            expect_state(5, 4, 4, 0);
        end
        // A release bounce must not re-arm the held key.
        apply_keys(RELEASED, 2);
        apply_keys(UP, DEBOUNCE_CYCLES + 3);
        expect_state(5, 4, 4, 0);
        apply_keys(RELEASED, DEBOUNCE_CYCLES + 3);
        button(UP);
        expect_state(6, 4, 4, 0);
        $display("PASS press/release bounce, hold and re-arm; update at edge N+%0d", DEBOUNCE_CYCLES + 2);

        select_band(2'b01);
        button(DOWN);
        expect_state(6, 3, 4, 0);
        select_band(2'b10);
        button(UP);
        expect_state(6, 3, 5, 0);
        select_band(2'b00);
        expect_state(6, 3, 5, 0);
        $display("PASS three independent gain registers and band selection retention");

        for (int level = 7; level <= 9; level++) begin
            button(UP);
            expect_state(level > 8 ? 8 : level, 3, 5, 0);
        end
        for (int level = 7; level >= -1; level--) begin
            button(DOWN);
            expect_state(level < 0 ? 0 : level, 3, 5, 0);
        end
        $display("PASS gain saturates at 0 and 8 without wrapping");

        select_band(2'b11);
        button(UP);
        button(DOWN);
        expect_state(0, 3, 5, 0);
        apply_keys(BYPASS_KEY, 2);
        apply_keys(RELEASED, DEBOUNCE_CYCLES + 3);
        expect_state(0, 3, 5, 0);
        apply_keys(BYPASS_KEY, 5 * DEBOUNCE_CYCLES);
        expect_state(0, 3, 5, 1);
        apply_keys(RELEASED, DEBOUNCE_CYCLES + 3);
        button(BYPASS_KEY);
        expect_state(0, 3, 5, 0);
        $display("PASS no-selection mode and debounced bypass toggling");

        select_band(2'b10);
        button(UP & DOWN);
        expect_state(0, 3, 5, 0);
        button(UP & BYPASS_KEY);
        expect_state(0, 3, 6, 1);
        $display("PASS simultaneous up/down cancel; bypass independent of gain");

        // A reset also cancels a partially debounced button.
        apply_keys(UP, 3);
        reset_controller();
        repeat (DEBOUNCE_CYCLES + 3) @(negedge clk);
        expect_state(4, 4, 4, 0);
        button(DOWN);
        expect_state(4, 4, 3, 0);
        $display("PASS reset clears gain, bypass and pending debounce");
        $display("PASS tb_gain_controller: 6 test groups, %0d state checks", state_checks);
        $finish;
    end
endmodule
