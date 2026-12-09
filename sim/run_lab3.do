cd [file dirname [info script]]
onerror {quit -code 1 -force}
file mkdir ../doc/simulation/tv3
vlib work
vlog -sv +incdir+../coeff +incdir+../tb ../rtl/bass_mid/biquad_df1.sv ../rtl/bass_mid/bass_eq.sv ../rtl/bass_mid/mid_eq.sv ../rtl/treble_control/treble_eq.sv ../rtl/treble_control/gain_controller.sv ../rtl/top/equalizer_chain.sv ../rtl/top/lab3_top.sv ../rtl/audio/*.sv ../rtl/common/i2c_master_write.sv ../rtl/common/sync_bus_2ff.sv ../tb/models/audio_pll.sv ../tb/tb_equalizer_chain.sv ../tb/tb_lab3_top.sv ../tb/tb_cdc_mailbox.sv
if {![info exists lab3_tests]} {set lab3_tests {tb_equalizer_chain tb_lab3_top tb_cdc_mailbox}}
foreach tb $lab3_tests {
    vsim -onfinish stop -voptargs=+acc -l ../doc/simulation/tv3/${tb}.log work.$tb
    onbreak {resume}
    run -all
    if {[examine -radix unsigned /$tb/test_pass] != 1} {quit -code 1 -force}
    quit -sim
}
if {[lsearch $lab3_tests tb_equalizer_chain] >= 0} {
    file rename -force chain_response.csv ../doc/simulation/tv3/chain_response.csv
}
quit -code 0 -force
