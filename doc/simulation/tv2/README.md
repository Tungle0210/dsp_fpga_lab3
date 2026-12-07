# Lab 3 · Thành viên 2

Phần TV2 gồm [Treble High-Shelf](../../../rtl/treble_control/treble_eq.sv) và
[Gain Controller](../../../rtl/treble_control/gain_controller.sv). Hai module
được mô phỏng riêng bằng PCM và KEY/SW giả lập theo
[đặc tả v1.0](../../../docs/SPECIFICATION.md).

## Treble EQ

- High-shelf IIR biquad, (f_0 = 4) kHz, (S = 1), (f_s = 48) kHz. Bảng
  Q5.27 lấy từ [hệ số đã chốt](../../../docs/COEFFICIENTS_Q5_27.md) và được
  lưu trong `case` của RTL. `gain_sel = 0..8` tương ứng −12 đến +12 dB theo
  bước 3 dB. Giá trị 4 hoặc 9..15 dùng bộ hệ số unity.
- Với `input_valid=1` ngay trước cạnh lên N, module dùng cả bộ hệ số theo
  `gain_sel` tại cạnh đó. Ba tích feedforward và hai hệ số feedback được
  ghi cùng cạnh N. Cạnh N+1 ghi tổng feedforward, cạnh N+2 cập nhật state
  feedback, cạnh N+3 ghi `sample_out` và bật `output_valid`. Gain có thể
  đổi ở mẫu kế tiếp và giữ lịch sử IIR. Thay đổi gain giữa các mẫu chỉ ảnh
  hưởng mẫu được nhận sau đó.
- **Latency 3 clock = 60 ns ở 50 MHz.** Khoảng cách nhận mẫu tối thiểu là
  **1 clock** trong mô phỏng. `input_valid` có thể lên ở các cạnh liên tiếp,
  mỗi cạnh là một mẫu. Reset active-low xóa lịch sử và hủy các mẫu đang
  trong pipeline. TV3 chỉ lấy mẫu ra tại `output_valid`.

### Fixed-point và clipping

PCM24 signed Q1.23 được mở rộng dấu và dịch trái 5 bit sang Q4.28. Mỗi
tích 32 × 32 là signed 64-bit Q9.55. Tổng năm tích dùng 67 bit có dấu, với
công thức `b0*x0 + b1*x1 + b2*x2 - a1*y1 - a2*y2`. Sau khi cộng mới làm
tròn về Q4.28 bằng dịch phải 27 bit, round-to-nearest ties-to-even, rồi
bão hòa state signed 32-bit. Đường ra làm tròn thêm một lần khi dịch phải
5 bit và bão hòa về PCM24 trong khoảng −8.388.608 đến +8.388.607.

Feedback giữ state Q4.28 trước bước bão hòa PCM. Vì interface từng tầng
là PCM24, tín hiệu quá biên có thể clip trước khi tới tầng kế tiếp. Khi
đo gain, testbench dùng tone biên độ 10% full-scale hoặc ba tone 5% mỗi
tone. Ca clipping riêng dùng mẫu luân phiên hai rail tại gain +12 dB.

## Gain Controller

| Ngõ vào | Hành vi |
| --- | --- |
| `rst_n` từ KEY[0] | Reset mức thấp. Ba gain về 4 (0 dB), `bypass=0`. TV3 cấp reset đã xử lý ở top-level và nhả reset đồng bộ với `clk`. |
| `sw[1:0]` | 00 Bass, 01 Mid, 10 Treble, 11 bỏ qua tăng/giảm. |
| `key_n[1]` | Nhấn mức thấp để tăng một nấc, tối đa 8 (+12 dB). |
| `key_n[2]` | Nhấn mức thấp để giảm một nấc, tối thiểu 0 (−12 dB). |
| `key_n[3]` | Nhấn mức thấp để đảo `bypass`, kể cả khi SW=11. TV3 dùng cờ này cho mux bypass. |

SW và KEY[3:1] đi qua hai tầng đồng bộ. Bộ debounce theo mẫu
`debounce.sv` của Lab 1, kiểm tra cả lúc nhấn và nhả. Giữ nút chỉ tạo
một xung. Chọn SW ổn định trước khi nhấn vì module dùng giá trị SW đã
đồng bộ ở cạnh cập nhật gain. Hai xung tăng/giảm trùng chu kỳ triệt tiêu
nhau. Bypass vẫn được xử lý độc lập.

`DEBOUNCE_CYCLES` mặc định 1.000.000 clock (20 ms ở 50 MHz). Nếu cạnh
N là cạnh đầu tiên lấy mẫu mức thấp ổn định, gain hoặc bypass cập nhật
ở N + `DEBOUNCE_CYCLES` + 2. Testbench giảm tham số xuống 4 để kích
thích dội và đo được cập nhật ở N+6.

## Mô phỏng và số đo

Chạy từ thư mục root của repo với Icarus Verilog 12.0:

```sh
sh tb/run_tv2.sh
```

| Bằng chứng | Nội dung |
| --- | --- |
| [tv2_simulation.log](tv2_simulation.log) | Hai TB self-checking PASS, 7 nhóm Treble và 6 nhóm điều khiển. Có phiên bản simulator, commit nền và SHA-256 của RTL/TB. |
| [treble_response.csv](treble_response.csv) | 72 phép đo single-tone (9 mức × 8 tần số), 3 phép đo từ multi-tone tại +12 dB. Cột đo lấy từ tương quan sin/cos của PCM vào và ra, sau 480 mẫu quá độ và trong cửa sổ 480 mẫu. Cột reference tính (H(e^{jomega})) độc lập từ công thức high-shelf số thực trong TB. |
| [tv2_waveforms.png](tv2_waveforms.png) | Waveform có chú thích trích từ VCD. Treble nhận impulse ở 50 ns và trả kết quả ở 110 ns. KEY[1] dội ở 120–220 ns, giữ thấp từ 360 ns và tăng Bass từ 4 lên 5 ở 490 ns. |
| [tv2_treble.vcd.gz](tv2_treble.vcd.gz) và [tv2_gain.vcd.gz](tv2_gain.vcd.gz) | Waveform gốc. Treble ghi các ca kiểm thử chức năng đầu tiên. Controller ghi toàn bộ ca kiểm thử. |

Ở thiết lập **+12 dB**, số đo single-tone lần lượt là **+0,000006 dB ở
100 Hz**, **+0,057559 dB ở 1 kHz**, **+6,000001 dB ở 4 kHz** và
**+11,766430 dB ở 10 kHz**. Sai lệch lớn nhất trong bảng là **0,00001380 dB**
so với ngưỡng 1 dB. TB Treble kiểm tra 72.164 mẫu ra, gồm cả lịch valid
1042/1042/1041 clock của audio 48 kHz và ca nhận liên tục mỗi clock.

RTL đã qua `verilator --lint-only -Wall` cho từng module. Latency và
throughput là kết quả mô phỏng chức năng. Fmax, timing, mức sử dụng DSP
và demo âm thanh trên DE10 cần kết quả Quartus/TimeQuest và kiểm thử top
của TV3.
