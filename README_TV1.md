# TV1 – Bass + Mid IIR (branch `feat/tv1-bass-mid`)

```
rtl/bass_mid/  biquad_df1.sv  bass_eq.sv  mid_eq.sv
coeff/         bass_coeff.svh mid_coeff.svh   (Q5.27, {b0,b1,b2,a1,a2}, 9 bo moi band)
tb/            tb_bass_eq.sv  tb_mid_eq.sv    (tu kiem tra PASS/FAIL)
sim/           Makefile  run.do
doc/simulation/ tb_*_eq.log  freq_response_*.csv  qformat.md
```
Chay: `cd sim && make`  → cuoi log phai co `TB_BASS_EQ: PASS` va `TB_MID_EQ: PASS`.
Khong phu thuoc TV2/TV3. Interface dung SPEC v1.0.
