# Ma trận kiểm chứng TV3

Ngày chạy: 07/12/2026, Asia/Saigon. Baseline main `e7b5615a4181a0150fb200817393efb5ecade649`.
Simulator thực dùng: **ModelSim Altera Starter Edition 10.1d (2012.11)**.
Questa Altera Starter 2025.2 hiện lỗi checkout license; không dùng log cũ
để nhận kết quả lần này. Không dùng Python, MATLAB hoặc cocotb.

## RTL đơn vị — kiểm tra riêng

Lệnh: `cd sim; vsim -c -do run_units.do`.

| Testcase | Trạng thái | Bằng chứng / số đếm |
|---|---|---|
| TB Bass gốc, 11 nhóm | PASS | [tb_bass_eq.log](tb_bass_eq.log), 487302 check, 0 lỗi |
| TB Mid gốc, 11 nhóm | PASS | [tb_mid_eq.log](tb_mid_eq.log), 487296 check, 0 lỗi |
| TB Treble gốc, 7 nhóm | PASS | [tb_treble_eq.log](tb_treble_eq.log), 72164 mẫu; latency 3 clock; II=1 |
| TB Gain Controller gốc, 6 nhóm | PASS | [tb_gain_controller.log](tb_gain_controller.log), 60 check |

Bass/Mid TB báo latency 7 theo cách đếm task `push` (bao gồm cạnh quan sát).
Đọc FSM cho thấy chấp nhận tại N, năm MAC N+1..N+5, output sau N+6.
TV3 đo cạnh nhận chain tới cạnh output trực tiếp bằng scoreboard, không
cộng cơ học các con số 7+7+3 từ comment. TV1/TV2 RTL filter không sửa.
Treble được chạy cả valid liên tiếp và gain đổi từng mẫu; không tìm thấy
lỗi feedback trong các stimulus này.

`tb_mid_eq.sv:419,425` có hai `if(0)` tắt yêu cầu DC full-scale phải clip
khi sel=8. Peaking EQ có DC gain gần 1, không phải +12 dB: hệ số lượng tử
làm kết quả steady-state +FS là 8388603 và −FS là −8388604. Hai assertion
đó không phải yêu cầu đúng về peaking filter. Giữ nguyên bài TV1; chain TB
bổ sung ±FS DC với Mid=8, Bass/Treble=4, 3000 mẫu mỗi dấu và yêu cầu sai
khác unity không quá 8 LSB. Ca sine 1 kHz overdrive trong TB gốc vẫn kiểm
clipping thật. Không khôi phục assertion sai hoặc sửa expected cho vừa DUT.

## EQ chain — kiểm tra riêng

Lệnh: `cd sim; vsim -c -do run_lab3.do`.
[tb_equalizer_chain.log](tb_equalizer_chain.log): **PASS**, 497295 mẫu nhận,
497294 mẫu kiểm tra; đúng một mẫu bị hủy có chủ đích bởi reset. **19 clock**
latency, **20 clock** khoảng cách nhận nhỏ nhất của wrapper one-in-flight.

| Testcase | Trạng thái |
|---|---|
| Reset, zero, impulse, gain 0..8, invalid 9..15 | PASS |
| Bypass bit-exact, đổi bypass/gain/input trong pipeline | PASS |
| Gain đổi theo bộ ba khác nhau giữa 600 mẫu | PASS |
| Valid khi busy, đúng cạnh hoàn tất và cạnh ready đầu tiên | PASS |
| Reset giữa pipeline, không output giả sau reset | PASS |
| ±FS unity, DC Mid, overdrive alternating ±FS | PASS |
| 81 single-tone (3 band × 9 gain × 3 tần số) | PASS |
| 3 phép đo multi-tone khi cả ba band=+12 dB | PASS |

[chain_response.csv](chain_response.csv) chứa 84 phép đo. Mỗi phép bỏ 960
mẫu quá độ và tương quan 4800 mẫu; single-tone biên độ 120000 LSB,
multi-tone 120000 LSB mỗi thành phần. Đối chiếu tổng đáp ứng ba biquad từ
công thức RBJ độc lập, sai số cho phép 0.1 dB. Reference không đọc LUT hoặc
state DUT. Scoreboard so từng PCM với recurrence số thực, clip từng band;
dung sai 32 LSB cho lượng tử hệ số/state xuyên ba tầng, bypass bắt buộc
bit-exact. Phép đo đáp ứng và kiểm tra ±FS/DC riêng bổ sung cho oracle này.
Sai số đáp ứng lớn nhất trong CSV đã chạy là **0.000058 dB**.

## Audio / CDC / Top — kiểm tra riêng

[tb_lab3_top.log](tb_lab3_top.log): **PASS**. Trước fault injection,
1814 ADC stereo frames, 1817 DAC frames, 1067 EQ results được quan sát
xuyên các epoch startup/reset; bộ đếm DAC gồm cả frame zero trước config.
Đó không phải số đo board hoặc 5 giây audio liên tục.

| Testcase | Trạng thái / điều kiện |
|---|---|
| I²S delay bit, 32-bit slots, PCM24 signed, padding, LR phase | PASS, serializer/decoder dựa trên chân BCLK/LRCLK |
| ADC Left != Right, frame có số thứ tự duy nhất | PASS, raw RX so với stimulus ngoài DUT |
| RX CDC 48-bit atomicity/order | PASS, queue theo từng stereo frame |
| DAC L=R, đúng mẫu n+2, bypass bit-exact | PASS |
| Nhịp audio thật phát sinh từ I²S | PASS, period 20832..20835 ns trong model 48 kHz |
| Startup / PLL unlock-relock / reset / codec NACK | PASS, chưa config thì DAC zero |
| Gain độc lập, SW chọn, KEY/bypass, LED | PASS; debounce/bounce/saturation chi tiết ở TB controller |
| Pha DACDAT/LR launch cho SDC event clock | PASS, assertion chỉ cho đổi tại BCLK xuống |
| TX mailbox bị force busy 4 frame | PASS nếu queue-overrun và deadline-underrun đều báo, reset khôi phục |
| Mailbox stress hai clock không đồng bộ | PASS, [tb_cdc_mailbox.log](tb_cdc_mailbox.log), 10002 transfer atomic, busy rejection, reset release lệch |

Model PLL chỉ ở `tb/models/audio_pll.sv`, không có trong QSF. ACK model
dùng trạng thái ACK của I²C master để kéo SDA; sequencer/config/I²C master
thật vẫn chạy. Đây không phải mô hình analog CODEC hoặc kiểm định điện I²C.

## Negative controls — kiểm tra riêng

Lệnh sau regression: `vsim -c -do run_negative.do`.

| Phá hỏng có chủ đích, chỉ trong thư mục sim/negative | Kết quả |
|---|---|
| Bỏ mux raw bypass | Assertion FAIL như kỳ vọng, [negative_bypass.log](negative_bypass.log) |
| Ép DAC Right=0 | Assertion FAIL như kỳ vọng, [negative_stereo.log](negative_stereo.log) |

[run_negative_console.log](run_negative_console.log) xác nhận cả hai lỗi
bị bắt và compile lại module nguồn gốc sau mỗi negative control. Không
commit RTL đã phá. Các TB mới chỉ bật `test_pass` ngay trước `$finish`;
runner đọc unsigned flag và trả exit 1 nếu test dừng sớm. TB đơn vị gốc
còn được kiểm tra errors/số lượng hoàn tất, không chỉ dựa exit 0 simulator.

## Giới hạn nghiệm thu

Quartus/timing có [báo cáo riêng](../../synthesis/tv3/TIMING.md).
BOARD **NOT RUN**; chưa có JTAG download, video demo, đo nhiễu/THD/analog,
độ trễ ADC/DAC analog hoặc phép đo clock vật lý. Test CDC số kiểm chứng
protocol, không mô phỏng xác suất metastability. Tình huống ép TX busy
cố ý làm mất deadline, chỉ được miễn so sánh stream trong đúng fault window;
nominal 48 kHz không cho phép drop/duplicate/reorder hoặc LED5 báo lỗi.
