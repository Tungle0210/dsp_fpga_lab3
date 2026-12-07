set report_dir [file normalize ../doc/synthesis/tv3]
project_open project/lab3_top
create_timing_netlist
read_sdc
update_timing_netlist
report_timing -hold -npaths 12 -detail full_path -file $report_dir/hold_paths.rpt
report_timing -setup -npaths 12 -detail full_path -file $report_dir/setup_paths.rpt
report_clocks -file $report_dir/clocks.rpt
project_close
