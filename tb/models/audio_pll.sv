`timescale 1ns/1ps
// Simulation-only replacement for the vendor PLL. Tests may remove lock.
// This models frequency and reset/lock sequencing, not analog PLL behavior.
module audio_pll(input wire refclk,rst,output wire clk_12m288,output logic locked=0);
    logic osc=0;
    logic allow_lock=1;
    always #40.690104167 osc=~osc;
    assign clk_12m288=osc;
    always @(posedge refclk or posedge rst)
        if(rst) locked<=0; else locked<=allow_lock;
endmodule
