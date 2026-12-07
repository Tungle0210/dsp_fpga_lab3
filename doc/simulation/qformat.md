# TV1 – Bass & Mid Equalizer: Q-format, latency, handshake

Module: `bass_eq` (Low-Shelf 250 Hz, S=1), `mid_eq` (Peaking 1 kHz, Q=0.75)
Core dùng chung: `biquad_df1` (Direct Form I, 1 bộ nhân, chạy tuần tự).
Fs = 48 kHz, clk DSP = 50 MHz (≈ 1041.67 clk/mẫu), reset `rst_n` active-low.

## 1. Phương trình lọc và quy ước hệ số

```
y[n] = b0·x[n] + b1·x[n-1] + b2·x[n-2] - a1·y[n-1] - a2·y[n-2]      (đã chia a0 → a0 = 1)
```
Thứ tự bộ hệ số trong `coeff/*_coeff.svh`: `{b0, b1, b2, a1, a2}` (a1, a2 lưu **đúng dấu của mẫu số** `1 + a1 z⁻¹ + a2 z⁻²`, RTL trừ chúng).
Mỗi band có 9 bộ (gain_sel 0..8 ↔ −12…+12 dB, bước 3 dB). `gain_sel = 4` ↔ b = a (lọc trong suốt, KHÔNG phải bypass).

## 2. Q-format

| Tín hiệu | Định dạng | Độ rộng | Ghi chú |
|---|---|---|---|
| `sample_in`, `sample_out` | signed PCM24 = Q1.23 | 24 | full-scale = ±1.0 |
| Nội bộ IIR (x, y, state) | signed **Q4.28** | 32 | dải ±8.0 → dư 18 dB headroom trên full-scale |
| Hệ số | signed **Q5.27** | 32 | dải ±16.0 |
| Tích x·coef | Q9.55 | 64 | 32×32 signed |
| Accumulator | Q9.55 | **72** | 5 tích, không tràn |
| Phần dư làm tròn `rem` | Q9.55 (|rem| ≤ 2²⁶) | 28 | error feedback |

### Chuyển đổi
- **PCM24 → Q4.28**: `{{3{x[23]}}, x, 5'b0}` (dịch trái 5 bit, mở rộng dấu 3 bit).
- **Q9.55 → Q4.28**: `(acc + 2²⁶) >>> 27` (làm tròn gần nhất), **saturate** về [−2³¹, 2³¹−1].
- **Q4.28 → PCM24**: `(y + 16) >>> 5` (làm tròn), **saturate** về [−2²³, 2²³−1] = [−8388608, 8388607].
  State IIR **không** bị clip ở 24 bit (chỉ clip ở ngõ ra), nên bộ lọc không bị méo/dao động khi ngõ ra bão hòa.

### Error feedback (fraction saving)
Cực của low-shelf 250 Hz ở 48 kHz nằm sát z=1 (1 + a1 + a2 ≈ 6·10⁻⁴), nên nhiễu làm tròn ở DF1 bị khuếch đại ≈ 1/(1+a1+a2) ≈ 1600 lần ở tần số thấp.
Bản chưa có error feedback cho thấy trong mô phỏng: sau impulse, ngõ ra **kẹt ở ±7…10 LSB** (limit cycle) và lệch golden đến 24 LSB với chuỗi ±full-scale.
Giải pháp: phần dư `rem = acc − (y_sat << 27)` được cộng lại vào accumulator của mẫu kế tiếp (nhiễu làm tròn bị định hình theo (1 − z⁻¹), triệt tiêu ở DC). `rem` bị xóa về 0 khi bão hòa (chống windup).
Kết quả: lệch golden double-precision **≤ 1 LSB PCM24** ở mọi test, impulse suy về đúng 0.

## 3. Quy tắc khác
- **`gain_sel > 8`** → ép về 4 (0 dB). Được kiểm tra trong T11.
- **Chốt hệ số**: 5 hệ số được latch cùng lúc tại chu kỳ `input_valid`; đổi `gain_sel` khi đang xử lý chỉ có tác dụng từ mẫu kế tiếp (T10).
- **Làm tròn**: round-half-up (cộng nửa LSB rồi dịch số học).
- **Reset**: async-assert, active-low; xóa state, `rem`, hệ số đã chốt, `output_valid` (T3).

## 4. Latency và handshake

| Mục | Giá trị |
|---|---|
| Latency `input_valid` → `output_valid` | **7 chu kỳ clock** (đo trong TB, T2) |
| Thời gian mỗi mẫu 48 kHz | 1041.67 clk → còn dư ≈ 1035 clk |
| Throughput tối đa | 1 mẫu / 8 clk (IDLE + 5 MAC + OUT + 1) – dư rất nhiều so với 48 kHz |
| Quy ước | 1 `input_valid` (xung 1 chu kỳ) ↔ đúng 1 `output_valid` (xung 1 chu kỳ), theo thứ tự |
| Khi đang bận | `input_valid` đến lúc đang xử lý bị bỏ qua; nguồn phải cách ≥ 8 clk (thực tế 1042 clk) |
| `sample_out` | giữ ổn định từ `output_valid` cho đến mẫu kế tiếp |

Chuỗi FSM: `IDLE` (nhận mẫu, chốt hệ số) → `MAC` ×5 (x0·b0, x1·b1, x2·b2, y1·a1, y2·a2) → `OUT` (làm tròn, saturate, cập nhật state, phát valid).

## 5. Kết quả kiểm chứng (log: `tb_bass_eq.log`, `tb_mid_eq.log`)

| Test | Bass | Mid |
|---|---|---|
| T1 hệ số vs RBJ (real trong SV) | lệch ≤ 0.5 LSB Q5.27, cực trong vòng tròn đơn vị | tương tự |
| T2 latency | 7 clk | 7 clk |
| T3 reset giữa chừng | PASS | PASS |
| T4 impulse ×9 gain | lệch ≤ 1 LSB, y[2999] = 0 | tương tự |
| T5 ma trận 9 gain × {100 Hz, 1 kHz, 10 kHz} | lệch lý thuyết < 0.05 dB (thực tế < 0.001 dB) | tương tự |
| T6 quét 20 Hz–20 kHz (sel 0 và 8) → CSV | 250 Hz = ½ gain cài đặt; 20 Hz ≈ gain cài đặt | 1 kHz = đúng gain cài đặt |
| T7 multi-tone 100 Hz + 1 kHz + 10 kHz | từng thành phần đúng gain; lệch ≤ 1 LSB | tương tự |
| T8 +FS, −FS, sin full-scale +12 dB, ±FS Nyquist, ngẫu nhiên | bão hòa đúng, không wrap, lệch ≤ 1 LSB | tương tự |
| T9 handshake ở 48 kHz thật (1042 clk/mẫu) | 200 vào → 200 ra | tương tự |
| T10 đổi gain_sel ngay sau input_valid | PASS | PASS |
| T11 gain_sel = 9..15 → 0 dB | PASS | PASS |

Tổng ≈ 4.9·10⁵ check mỗi testbench, 0 lỗi. Sai lệch giữa gain đo (correlation) và gain lý thuyết tính từ bảng hệ số: < 10⁻⁵ dB.

## 6. Cách chạy lại
```
cd sim && make            # Icarus Verilog: tạo log + CSV trong doc/simulation/
vsim -c -do run.do        # ModelSim/Questa
```
Đồ thị đáp ứng tần số: mở `freq_response_bass.csv` / `freq_response_mid.csv` bằng Excel (cột `freq_hz` – `measured_db` vs `theory_db`, trục tần số log).
