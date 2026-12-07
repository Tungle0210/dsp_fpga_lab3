# Run after run_lab3.do, using the same compiled dependency library.
cd [file dirname [info script]]
onerror {quit -code 1 -force}
file mkdir negative
foreach case {bypass stereo} {
    if {$case == "bypass"} {
        set source ../rtl/top/equalizer_chain.sv
        set old {sample_out <= bypass_sample ? raw_sample : treble_sample;}
        set new {sample_out <= treble_sample;}
        set tb tb_equalizer_chain
    } else {
        set source ../rtl/top/lab3_top.sv
        set old {tx_pending_data <= {eq_out,eq_out};}
        set new {tx_pending_data <= {eq_out,24'sd0};}
        set tb tb_lab3_top
    }
    set f [open $source r]; set original [read $f]; close $f
    if {[string first $old $original] < 0} {error "Mutation target missing"}
    set f [open negative/${case}.sv w]
    puts $f [string map [list $old $new] $original]; close $f
    vlog -sv negative/${case}.sv
    vsim -onfinish stop -voptargs=+acc -l ../doc/simulation/tv3/negative_${case}.log work.$tb
    onbreak {resume}
    run -all
    if {[examine -radix unsigned /$tb/test_pass] != 0} {quit -code 1 -force}
    quit -sim
    set f [open ../doc/simulation/tv3/negative_${case}.log r]; set log [read $f]; close $f
    if {![string match {*Fatal*} $log]} {error "Negative control did not fail by assertion"}
    puts "PASS negative control $case: real assertion rejected mutated RTL"
    vlog -sv $source
}
quit -code 0 -force
