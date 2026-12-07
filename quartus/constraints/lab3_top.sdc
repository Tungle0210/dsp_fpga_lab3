# Lab 2 pin timing budgets retained; Lab 3 instance collections checked below.
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
derive_pll_clocks
proc require_nodes {nodes label} {
    if {[get_collection_size $nodes] == 0} {error "Empty timing collection: $label"}
    return $nodes
}
set ap [require_nodes [get_pins -compatibility_mode {u_audio_pll|u_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}] PLL]
create_generated_clock -name AUD_BCLK -source $ap -divide_by 4 [require_nodes [get_registers {*u_serial*bclk_div[1]}] BCLK_REG]
create_generated_clock -name AUD_BCLK_PIN -source [get_pins -compatibility_mode {u_serial|bclk_div[1]|q}] -master_clock AUD_BCLK -divide_by 1 [get_ports AUD_BCLK]
create_generated_clock -name AUD_MCLK -source $ap -divide_by 1 [get_ports AUD_XCK]
# These two registers have an explicit /4 clock enable (bclk_div == 2'b11).
# Their effective launch events are BCLK falling edges, never BCLK rising edges.
# Model that periodic enable at the register clock pins: using the undivided
# MCLK here creates impossible same-edge DAC hold checks. This is an event
# clock for STA, not a new clock/gate in RTL. channel has an additional /32 CE;
# using every falling BCLK for it is conservative. All other I2S flops retain
# the full-rate MCLK constraint. No data path is cut or given false hold slack.
create_generated_clock -name I2S_FALL_ENABLE -source $ap -divide_by 4 -invert [require_nodes [get_pins -compatibility_mode {u_serial|aud_dacdat|clk u_serial|channel|clk}] I2S_ENABLED_CLOCKS]
derive_clock_uncertainty
set_input_delay -clock AUD_BCLK_PIN -clock_fall -max 12.0 [get_ports AUD_ADCDAT]
set_input_delay -clock AUD_BCLK_PIN -clock_fall -min 0.0 [get_ports AUD_ADCDAT]
set_output_delay -clock AUD_BCLK_PIN -max 12.0 [get_ports {AUD_DACDAT AUD_DACLRCK AUD_ADCLRCK}]
set_output_delay -clock AUD_BCLK_PIN -min -10.0 [get_ports {AUD_DACDAT AUD_DACLRCK AUD_ADCLRCK}]
set_false_path -from [get_ports {SW[*]}] -to [require_nodes [get_registers {*u_control*sw_meta* *u_sw_sync*sync_ff1*}] SW_META]
set_false_path -from [get_ports {KEY[1] KEY[2] KEY[3]}] -to [require_nodes [get_registers {*u_control*key_meta*}] KEY_META]
set_false_path -from [get_ports {KEY[0]}]
foreach pattern {*u_lock_sync*sync_ff1* *u_ready_sync*sync_ff1* *u_overrun_sync*sync_ff1* *u_rx_mailbox*req_meta *u_rx_mailbox*ack_meta *u_tx_mailbox*req_meta *u_tx_mailbox*ack_meta} {
    set_false_path -to [require_nodes [get_registers $pattern] $pattern]
}
# Bundled data remains immutable until the return ACK crosses two source flops.
# Do not cut the bus: constrain its routing against the two-flop request delay.
foreach box {u_rx_mailbox u_tx_mailbox} {
    set src [require_nodes [get_registers *$box*hold_src*] ${box}_hold]
    set dst [require_nodes [get_registers *$box*dst_data*] ${box}_dst]
    set_max_delay 20.0 -from $src -to $dst
    set_min_delay 0.0 -from $src -to $dst
}
set_false_path -to [get_ports {LEDR[*]}]
set_input_delay -clock CLOCK_50 -max 5.0 [get_ports FPGA_I2C_SDAT]
set_input_delay -clock CLOCK_50 -min 0.0 [get_ports FPGA_I2C_SDAT]
set_output_delay -clock CLOCK_50 -max 10.0 [get_ports {FPGA_I2C_SCLK FPGA_I2C_SDAT}]
set_output_delay -clock CLOCK_50 -min 0.0 [get_ports {FPGA_I2C_SCLK FPGA_I2C_SDAT}]
