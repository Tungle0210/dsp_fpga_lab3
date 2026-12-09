# TV3 — Audio Equalizer trên DE10-Standard

Liên quan [Issue #3](https://github.com/Tungle0210/dsp_fpga_lab3/issues/3).
Baseline GitHub: `e7b5615a4181a0150fb200817393efb5ecade649`.
Source-level và simulation-level đã kiểm tra; xem [ma trận bằng chứng](doc/simulation/tv3/VERIFICATION.md).
**Hardware: NOT RUN — HARRY cần nạp và xác nhận trực tiếp.**

## Kiểm kê và nguồn kế thừa

| Nhóm file | Xử lý | Mục đích / rủi ro giao diện |
|---|---|---|
| TV1 `rtl/bass_mid/`, `coeff/`, TB gốc | Giữ nguyên | MAC tuần tự; không gửi input khi bận |
| TV2 `treble_eq.sv`, TB gốc | Giữ nguyên | Pipeline 3 clock; feedback được kiểm tra bằng TB nhận liên tiếp |
| TV2 `gain_controller.sv` | Sửa cú pháp tối thiểu, commit riêng | Quartus yêu cầu `generate` và `genvar` khai báo riêng; dùng chuyển độ rộng hằng qua kiểu đích cho ModelSim cũ |
| `rtl/audio/*.sv` | Kế thừa nguyên byte Lab 2 | I²S stereo, codec Line-In, mailbox 48 bit, reset |
| `rtl/common/{audio_pll.v,i2c_master_write.sv,sync_bus_2ff.sv}` | Kế thừa nguyên byte | PLL/I²C/đồng bộ trạng thái |
| `rtl/top/{equalizer_chain,lab3_top}.sv` | Viết mới | Ghép EQ, chốt điều khiển theo mẫu, CDC và chờ TX |
| `tb/tb_{equalizer_chain,lab3_top,cdc_mailbox}.sv`, `eq_reference.svh` | Viết mới | Scoreboard, RBJ độc lập, I²S pin-level, stress CDC |
| `quartus/project/`, `quartus/constraints/` | Chuyển từ Lab 2 | Giữ pin/device/PLL; thay source list, kiểm tra collection SDC |

ZIP được HARRY chỉ định tại `E:\DSPFPGALAB3\Group2_2313092_2313812_2310598_2313773_Lab2.zip`,
SHA-256 `5c26875c79b7745cd843e58a7465396cff78d7663de01d91f95b7115f04c2e6a`.
ZIP chứa `Group2_2313092_2313812_2310598_2313773_Lab2_Source.zip`; tên file ngoài không có `(5)` như tài liệu giao việc.
[Manifest](doc/simulation/tv3/reuse_sha256.csv) đối chiếu từng module kế thừa với bản giải nén.
Không import FIR/IIR, waveform generator, cache, SOF Lab 2 hay file backup.
Quyền tái sử dụng source nhóm dựa trên chỉ định của Leader trong yêu cầu này;
không tự thêm giấy phép cho mã của các thành viên hoặc IP vendor.

## Datapath và điều khiển

```text
WM8731 ADC stereo -> I²S -> RX mailbox 48 bit -> lấy ADC Left
  -> equalizer_chain: Bass -> Mid -> Treble -> mux raw/EQ cùng mẫu
  -> thanh ghi chờ TX -> TX mailbox {EQ, EQ} -> I²S -> DAC Left & Right
KEY/SW -> gain_controller -> chốt 3 gain và bypass khi nhận mẫu
```

`equalizer_chain` nhận mẫu tại cạnh `input_valid && !busy`. Nó chốt raw,
bypass và cả ba gain, rồi nối tầng sau bằng valid của tầng trước. Đã đo **19
clock từ cạnh nhận đến output_valid**, tương đương 380 ns tại 50 MHz.
`busy` hạ cùng output_valid; valid đặt ngay cạnh hoàn tất vẫn bị từ chối,
cạnh kế tiếp nhận được mẫu mới (**II=20 clock**). `overrun` sticky báo mọi
valid bị từ chối. Reset hủy mẫu đang xử lý và xóa state cả ba IIR.

Mỗi band chốt nguyên bộ 5 hệ số khi nhận valid. Các gain mà chain đã chốt
giữ nguyên tới khi hoàn tất, kể cả khi người dùng thao tác giữa pipeline.
Bypass vẫn chạy IIR để giữ lịch sử; chỉ mux kết quả cuối với raw của đúng mẫu.
Không đổi coefficients Q5.27, rounding hoặc headroom của TV1/TV2. Bão hòa
PCM24 tại từng tầng có thể làm méo khi boost nhiều band; không có attenuation
ngầm. Khi đo tuyến tính, TB dùng biên độ nhỏ; overdrive được kiểm tra riêng.

`lab3_top` lấy nhịp mẫu từ I²S và chuyển stereo atomically qua hai mailbox
ngược chiều. Có một thanh ghi chờ TX: chỉ gửi khi mailbox rảnh; nếu một kết
quả mới đến khi thanh ghi đầy thì giữ mẫu cũ và báo lỗi. RX khi mailbox bận
không gửi request mới, báo lỗi sticky. Nếu sau khi stream đã bắt đầu mà một
frame không có kết quả TX mới, cờ underrun báo lỗi thay vì che việc lặp mẫu.
Mỗi mẫu ADC frame n xuất ở DAC frame n+2 trong TB (từ cuối ADC frame tới đầu
DAC frame là một frame, khoảng 20.833 µs). Đây là latency số, không gồm bộ
lọc/chuyển đổi analog trong codec.

KEY0 hoặc PLL unlock reset đồng thời hai đầu mailbox; nhả reset đồng bộ
riêng từng domain. `codec_done && !codec_error` mới mở đường EQ; ready đi
qua 2FF vào audio domain, DAC giữ zero trước startup. Codec NACK yêu cầu
reset để thử cấu hình lại. `audio_pll` mô phỏng chỉ thay vendor PLL; codec
config và I²C master thật vẫn chạy với ACK/NACK mock.

## Mapping DE10

Các module kế thừa có trách nhiệm riêng: `wm8731_config_lab2` ghi các thanh
ghi bật Line-In/ADC/DAC và ACTIVE sau cùng. Nó dừng khi nhận NACK và báo
`config_error`, chỉ reset mới thử lại. `i2c_master_write` giữ địa chỉ/data
trong một giao dịch và phát ba byte với kiểm tra ACK. SDA chỉ kéo thấp hoặc
thả high-Z, dùng pull-up ngoài FPGA.

`wm8731_stereo_i2s` tạo BCLK/LRCLK, lấy 24 payload bit sau một delay bit và
chốt stereo frame hoàn chỉnh. TX chốt đồng thời hai kênh tại đầu frame.
`cdc_mailbox` giữ bus nhiều bit ổn định trong handshake toggle/ACK, chỉ cho
một transfer outstanding. `reset_sync` assert bất đồng bộ và nhả qua hai
flop trong clock đích; cả hai đầu mailbox nhận cùng sự kiện reset.

`audio_pll` dùng primitive PLL của vendor để tạo clock audio từ CLOCK_50.
`sync_bus_2ff` chỉ đồng bộ các tín hiệu trạng thái/control chậm; không dùng
nó thay cho handshake trên PCM stereo. `gain_controller` đồng bộ KEY/SW,
lọc cả press/release, rồi phát một lần cập nhật khi nhấn ổn định.

KEY0 reset; KEY1 tăng 3 dB; KEY2 giảm 3 dB; KEY3 toggle bypass.
SW[1:0]: 00 Bass / 01 Mid / 10 Treble / 11 không chọn; SW[9:2] không dùng.
Debounce mặc định 1.000.000 clock = 20 ms. Ba gain reset về 4 (0 dB), miền
0..8 tương ứng −12..+12 dB. Giữ nút chỉ tạo một lần cập nhật.

| LEDR | Ý nghĩa |
|---|---|
| [3:0] | gain_sel của band chọn; 15 nếu SW=11 |
| [4] | bypass hiện tại; mẫu đang xử lý dùng trạng thái đã chốt |
| [5] | sticky RX/TX/chain overrun hoặc TX frame underrun; reset để xóa |
| [6] | codec_error |
| [7] | không chọn band (SW=11) |
| [8] | hệ thống sẵn sàng (reset đã nhả, config_done, không config_error) |
| [9] | PLL lock đã đồng bộ vào CLOCK_50 |

## Chạy lại và Quartus

```powershell
cd sim
vsim -c -do run_units.do
vsim -c -do run_lab3.do
vsim -c -do run_negative.do
cd ../quartus/project
quartus_sh --flow compile lab3_top
cd ..
quartus_sta -t report_timing.tcl
```

Lượt này dùng ModelSim Altera **10.1d**; Questa 2025.2 khởi động nhưng không
checkout được license, nên không gán PASS cho Questa. Mã RTL thực được
compile trực tiếp, không dùng bản sao compatibility trong kết quả cuối.
Simulator runner kiểm tra hoàn tất và trả nonzero khi assertion làm test
dừng sớm; TB Bass/Mid gốc không `$fatal` nên runner còn kiểm tra biến `errors`.

Quartus Prime Lite **25.1std.0 Build 1129**, device **5CSXFC6D6F31C6**.
Xem [kết quả và ràng buộc timing](doc/synthesis/tv3/TIMING.md). SDC kiểm tra
collection trước khi áp dụng exception; mailbox held-bus vẫn có max/min
delay, không dùng asynchronous clock-group để cắt toàn bộ đường dữ liệu.

## Checklist HARRY nạp DE10

1. Mở QPF, Full Compilation và đọc setup/hold ở mọi corner; nạp SOF Lab 3 qua USB-Blaster.
2. Laptop Line-Out -> **LINE-IN**, loa chủ động -> **LINE-OUT**; bắt đầu âm lượng nhỏ.
3. Quan sát LED9/8 sáng, LED6/5 tắt; nhấn KEY3 để bypass và kiểm tra cả hai kênh loa.
4. Tắt bypass, ba gain=4; thử riêng Bass 100 Hz, Mid 1 kHz, Treble 10 kHz rồi multi-tone.
5. Kiểm tra tăng/giảm độc lập, giữ nút, SW=11, reset khi đang phát và bật/tắt bypass.
6. Thử boost nhỏ trước; full-scale +12 dB có thể clip. Kiểm tra LED5 không sáng và ghi video/log board thật.

Chưa nghiệm thu hardware, chưa có audio/video demo hoặc đo clock/analog trên board.
