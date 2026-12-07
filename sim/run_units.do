cd [file dirname [info script]]
onerror {quit -code 1 -force}
file mkdir ../doc/simulation/tv3
vlib work
vlog -sv +incdir+../coeff ../rtl/bass_mid/biquad_df1.sv ../rtl/bass_mid/bass_eq.sv ../rtl/bass_mid/mid_eq.sv ../rtl/treble_control/treble_eq.sv ../rtl/treble_control/gain_controller.sv ../tb/tb_bass_eq.sv ../tb/tb_mid_eq.sv ../tb/tb_treble_eq.sv ../tb/tb_gain_controller.sv
foreach tb {tb_bass_eq tb_mid_eq tb_treble_eq tb_gain_controller} {
    vsim -onfinish stop -voptargs=+acc -l ../doc/simulation/tv3/${tb}.log work.$tb
    onbreak {resume}
    run -all
    if {$tb == "tb_bass_eq" || $tb == "tb_mid_eq"} {
        if {[examine -radix decimal /$tb/errors] != 0} {quit -code 1 -force}
    }
    if {$tb == "tb_treble_eq" && [examine -radix decimal /$tb/checked_samples] != 72164} {quit -code 1 -force}
    if {$tb == "tb_gain_controller" && [examine -radix decimal /$tb/state_checks] != 60} {quit -code 1 -force}
    quit -sim
}
foreach csv {freq_response_bass.csv freq_response_mid.csv treble_response.csv} {
    file rename -force $csv ../doc/simulation/tv3/$csv
}
quit -code 0 -force
