# ModelSim / Questa (Quartus). Chay tu bat ky dau:  do <duong_dan>/tv1/sim/run.do
cd [file dirname [info script]]
file mkdir ../doc/simulation
if {[file exists work]} { vdel -lib work -all }
vlib work
vlog -sv +incdir+../coeff ../rtl/bass_mid/biquad_df1.sv ../rtl/bass_mid/bass_eq.sv ../tb/tb_bass_eq.sv
vlog -sv +incdir+../coeff ../rtl/bass_mid/biquad_df1.sv ../rtl/bass_mid/mid_eq.sv  ../tb/tb_mid_eq.sv
# Chay xong se in PASS/FAIL; log luu o ../doc/simulation, CSV nam trong thu muc sim/
vsim -c -l ../doc/simulation/tb_bass_eq.log work.tb_bass_eq -do "run -all; quit -sim"
vsim -c -l ../doc/simulation/tb_mid_eq.log  work.tb_mid_eq  -do "run -all; quit -sim"
file rename -force freq_response_bass.csv ../doc/simulation/freq_response_bass.csv
file rename -force freq_response_mid.csv  ../doc/simulation/freq_response_mid.csv
# waveform (GUI, test ngan): vsim work.tb_bass_eq ; add wave -r /* ; run 2 ms
