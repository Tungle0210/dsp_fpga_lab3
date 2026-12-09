# Quartus / TimeQuest — Lab 3

Lệnh: `cd quartus/project; quartus_sh --flow compile lab3_top`.
Tool: Quartus Prime Lite 25.1std.0 Build 1129, device 5CSXFC6D6F31C6.
Lượt cuối kết thúc 07/12/2026 22:37:14 (Asia/Saigon).

| Kiểm tra / số đo | Kết quả thực tế |
|---|---|
| Analysis & Synthesis | PASS |
| Fitter / Assembler / Full Compilation | PASS, 0 errors, 13 warnings |
| Multicorner setup / hold / recovery / removal / pulse width | PASS theo SDC hiện tại |
| DSP Fmax, slow 85 °C | 56.43 MHz (yêu cầu 50 MHz) |
| Worst setup slack | +2.279 ns |
| Worst hold slack | +0.092 ns |
| Recovery / removal slack | +11.511 / +0.481 ns |
| Minimum pulse-width slack | +1.233 ns |
| Design-wide TNS (mọi loại check) | 0.0 ns |
| Unconstrained clock / input / output / port path | 0 ở cả setup và hold |
| ALM / register | 1,127 / 1,688 |
| DSP / RAM bits / PLL | 21 / 0 / 1 |

Bằng chứng: [compile.log](compile.log), [map](lab3_top.map.rpt),
[fit](lab3_top.fit.rpt), [STA mọi corner](lab3_top.sta.rpt),
[hold paths](hold_paths.rpt), [setup paths](setup_paths.rpt), [clocks](clocks.rpt).
Các số này do project **Lab 3** tạo; không lấy utilization/slack Lab 2.
`report_timing.tcl` tạo thêm 12 đường setup/hold ở slow 85 °C; bảng multicorner
trong `lab3_top.sta.rpt` mới là nguồn của worst slack toàn thiết kế.

## Sửa constraint có bằng chứng

SDC gốc ràng buộc DACDAT như flop launch ở mọi cạnh MCLK. RTL kế thừa
`wm8731_stereo_i2s.sv:73` chỉ cập nhật `aud_dacdat` khi `bclk_div == 2'b11`,
tức mỗi BCLK xuống; `channel` cũng chỉ đổi tại một tập con của các cạnh này.
Khi place/route thay đổi, cách ràng buộc cũ tạo check hold từ cạnh MCLK trùng
cạnh BCLK lên, dù enable tại cạnh đó luôn bằng 0. Đã lưu
[STA trước sửa](pre_ce_clock_hold_fail.rpt) và
[đường hold lỗi −10.109 ns ở slow 85 °C](pre_ce_clock_hold_paths.rpt)
(worst multicorner −10.204 ns).

SDC mới dùng `I2S_FALL_ENABLE`, generated event clock /4, đảo pha BCLK,
tại clock pin của đúng hai register DACDAT/channel. Đây là mô hình sự kiện
clock-enable phục vụ STA; RTL vẫn dùng duy nhất clock audio, không tạo gated
clock. Với channel, dùng mọi BCLK xuống thay vì chỉ cạnh đổi LRCLK là bảo thủ.
Các register I²S còn lại vẫn phân tích full-rate MCLK. TB top kiểm tra rằng
DACDAT/LRCLK không đổi ngoài BCLK xuống và decode đủ delay bit, PCM24,
padding, 32-bit slot và thứ tự kênh. Không false-path đường DACDAT, không
giảm hold requirement 10 ns để xóa lỗi. Khi sửa divider/enable hoặc module
I²S, phải rà lại event clock và chạy lại assertion này.

RX/TX mailbox giữ data tới khi ACK quay lại. SDC chỉ cắt tới tầng meta của
toggle synchronizer; bus `hold_src -> dst_data` được ràng buộc max 20 ns,
min 0 ns. Clock group toàn domain không bị false-path. SW/KEY chỉ cắt tới
meta flop; reset KEY0 và LED không có synchronous external receiver.
Mọi wildcard exception được kiểm tra collection không rỗng khi đọc SDC.

## Điều kiện và cảnh báo còn lại

I/O audio kế thừa budget Lab 2: ADC data delay 0..12 ns tính từ BCLK xuống;
DAC/LR setup 12 ns, hold 10 ns. Đây là **ràng buộc thiết kế**, chưa đo delay
trên board/PCB và chưa nghiệm thu analog. Các số slack là kết quả STA theo
các giả thiết này, không phải phép đo setup/hold trên kit.

PLL/IP giữ nguyên từ source đã chỉ định. Netlist chọn tỉ lệ 519/(64×33) từ
50 MHz, tương ứng MCLK xấp xỉ **12.286932 MHz**, fs **47,995.827 Hz**
(−86.93 ppm so với danh định 48 kHz). TB mock dùng chính xác 12.288 MHz;
không coi đây là đo tần số oscillator/PLL trên board. Không tự thay IP
Lab 2 chỉ để loại sai số nhỏ này.

13 warning gồm chuyển độ rộng hằng `LAST_COUNT` (999999 nằm vừa 20 bit),
connectivity của SW[9:2] không dùng, thông báo LogicLock không có subscription
và PLL direct mode tự chọn compensation. Không có critical timing warning
trong lượt cuối; các cảnh báo vẫn giữ nguyên trong log. Báo cáo metastability
không tính được MTBF cho mọi chain; simulation số không chứng minh xác suất
metastability bằng 0.

## Sửa cú pháp TV2 tối thiểu

Quartus báo lỗi 10170 tại `gain_controller.sv` vòng `for (genvar ...)` không
có generate region; sau thêm generate còn yêu cầu khai báo genvar ngoài
header. Log ban đầu: [baseline_gain_controller_compile_fail.log](baseline_gain_controller_compile_fail.log).
Sửa thành `genvar key; generate for (key=1; key<=3; key=key+1) ... endgenerate`.
Hằng LAST_COUNT dùng chuyển độ rộng qua kiểu đích thay cho sized cast có
width là biểu thức, để ModelSim 10.1d parse được. Không đổi debounce,
state, reset, pulse, gain hoặc mapping. TB gốc 60 check vẫn PASS.

**BOARD: NOT RUN.** SOF được tạo bởi Assembler Lab 3; việc tạo SOF không
chứng minh board đã thu/phát âm thanh đúng.
