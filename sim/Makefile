# Chay: make        (Icarus Verilog >= 11)   |  make bass / make mid / make clean
# ModelSim/Questa: xem run.do
SRC  = ../rtl/bass_mid/biquad_df1.sv
INC  = -I ../coeff
OUT  = ../doc/simulation
all: bass mid

bass:
	iverilog -g2012 $(INC) -o bass.vvp $(SRC) ../rtl/bass_mid/bass_eq.sv ../tb/tb_bass_eq.sv
	vvp bass.vvp | tee $(OUT)/tb_bass_eq.log
	mv -f freq_response_bass.csv $(OUT)/

mid:
	iverilog -g2012 $(INC) -o mid.vvp $(SRC) ../rtl/bass_mid/mid_eq.sv ../tb/tb_mid_eq.sv
	vvp mid.vvp | tee $(OUT)/tb_mid_eq.log
	mv -f freq_response_mid.csv $(OUT)/

clean:
	rm -f *.vvp *.vcd freq_response_*.csv
