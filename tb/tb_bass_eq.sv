// ============================================================================
// tb_bass_eq.sv - Testbench tu kiem tra (PASS/FAIL) cho bass_eq  [TV1]
// ----------------------------------------------------------------------------
// Khong dung Python/MATLAB. Moi thu do/so sanh deu bang SystemVerilog:
//   * Do gain bang sine-cosine correlation (so nguyen chu ky, bo doan qua do)
//   * Dap ung ly thuyet |H(e^jw)| tinh truc tiep tu bang he so Q5.27 (real)
//   * Golden model double-precision (real) cho so sanh tung mau
//   * Doi chieu bang he so voi cong thuc RBJ Audio-EQ-Cookbook (real)
// Danh sach test:
//   1 he so  2 latency  3 reset  4 impulse  5 ma tran 9 gain x 100Hz/1k/10k
//   6 quet tan so -> CSV  7 multi-tone  8 signed/overflow/saturation
//   9 handshake @48 kHz  10 doi gain khi dang xu ly  11 gain_sel > 8
// Chay (tu thu muc sim/): xem sim/Makefile hoac sim/run.do
// ============================================================================
`timescale 1ns/1ps
module tb_bass_eq;
    localparam real    FS       = 48000.0;
    localparam real    PI       = 3.14159265358979323846;
    localparam integer SETTLE   = 1000;     // mau bo qua (qua do)
    localparam integer NMEAS    = 4800;     // mau do (nguyen chu ky voi f = boi 10 Hz)
    localparam integer SPACING  = 1042;     // ~ 50 MHz / 48 kHz = 1041.67 clk
    localparam integer TOL_LSB  = 2;        // dung sai so voi golden (LSB PCM24)
    localparam integer EXPECTED_LATENCY = 7;
    localparam real    TOL_DB   = 0.05;     // do vs ly thuyet tinh tu he so
    localparam real    TOL_SPEC = 0.10;     // do vs thong so danh nghia
    localparam real    SAT_F    = 100.0;  // tan so test saturation

    // ---------------- DUT ----------------
    logic               clk = 1'b0;
    logic               rst_n = 1'b0;
    logic               input_valid = 1'b0;
    logic signed [23:0] sample_in = '0;
    logic        [3:0]  gain_sel = 4'd4;
    wire                output_valid;
    wire  signed [23:0] sample_out;

    bass_eq dut (
        .clk(clk), .rst_n(rst_n), .input_valid(input_valid),
        .sample_in(sample_in), .gain_sel(gain_sel),
        .output_valid(output_valid), .sample_out(sample_out)
    );
    always #10 clk = ~clk;                  // 50 MHz

    `include "bass_coeff.svh"

    // ---------------- bo dem / kiem tra ----------------
    integer errors = 0, checks = 0;
    integer lat_cycles = 0;
    integer bad = 0, maxerr = 0, last_y = 0;

    task automatic check(input logic cond, input string msg);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  [FAIL] %s", msg); end
        end
    endtask

    // monitor handshake: dem output_valid, bat xung > 1 chu ky
    integer mon_cnt = 0, pulse_err = 0, mon_last = 0;
    logic   prev_ov = 1'b0;
    always @(posedge clk) begin
        prev_ov <= output_valid;
        if (rst_n && output_valid) begin
            mon_cnt  <= mon_cnt + 1;
            mon_last <= sample_out;
            if (prev_ov) pulse_err <= pulse_err + 1;
        end
    end

    // ---------------- ham toan hoc / bang he so ----------------
    function automatic integer iabs(input integer v);
        begin iabs = (v < 0) ? -v : v; end
    endfunction

    function automatic integer clip24(input real v);
        begin
            if (v > 8388607.0)        clip24 = 8388607;
            else if (v < -8388608.0)  clip24 = -8388608;
            else                      clip24 = $rtoi($floor(v + 0.5));
        end
    endfunction

    function automatic real tbl_coef(input integer sel, input integer k);
        logic [159:0]       cs;
        logic signed [31:0] v;
        begin
            cs = bass_coeff_set(sel[3:0]);
            v  = cs[159 - 32*k -: 32];
            tbl_coef = $itor(v) / 134217728.0;      // Q5.27 -> real
        end
    endfunction

    // |H(e^jw)| ly thuyet tu he so (mau so 1 + a1 z^-1 + a2 z^-2)
    function automatic real hdb(input integer sel, input real f);
        real w, b0, b1, b2, a1, a2, nr, ni, dr, di;
        begin
            w  = 2.0 * PI * f / FS;
            b0 = tbl_coef(sel,0); b1 = tbl_coef(sel,1); b2 = tbl_coef(sel,2);
            a1 = tbl_coef(sel,3); a2 = tbl_coef(sel,4);
            nr =   b0 + b1*$cos(w) + b2*$cos(2.0*w);
            ni = -(      b1*$sin(w) + b2*$sin(2.0*w));
            dr =  1.0 + a1*$cos(w) + a2*$cos(2.0*w);
            di = -(      a1*$sin(w) + a2*$sin(2.0*w));
            hdb = 10.0 * $log10((nr*nr + ni*ni) / (dr*dr + di*di));
        end
    endfunction

    // thong so danh nghia (RBJ low-shelf, S=1): tai 20 Hz ~ gain cai dat,
    // tai f0=250 Hz = mot nua gain cai dat, tren 10 kHz ~ 0 dB.  1000 = khong kiem tra.
    function automatic real spec_db(input real f, input real nom);
        begin
            if (f == 20.0)        spec_db = nom;
            else if (f == 250.0)  spec_db = nom / 2.0;
            else if (f >= 10000.0) spec_db = 0.0;
            else                  spec_db = 1000.0;
        end
    endfunction

    // he so RBJ low-shelf (S=1), da chia a0 -> thuc; k = 0..4 <-> b0 b1 b2 a1 a2
    function automatic real rbj_coef(input integer sel, input integer k);
        real db, A, w0, c, s, al, sA, b0, b1, b2, a0, a1, a2;
        begin
            db = (sel - 4) * 3.0;
            A  = $pow(10.0, db / 40.0);
            w0 = 2.0 * PI * 250.0 / FS;
            c  = $cos(w0); s = $sin(w0);
            al = s / 2.0 * $sqrt(2.0);                 // S = 1
            sA = 2.0 * $sqrt(A) * al;
            b0 =  A * ((A+1.0) - (A-1.0)*c + sA);
            b1 =  2.0 * A * ((A-1.0) - (A+1.0)*c);
            b2 =  A * ((A+1.0) - (A-1.0)*c - sA);
            a0 =       (A+1.0) + (A-1.0)*c + sA;
            a1 = -2.0 * ((A-1.0) + (A+1.0)*c);
            a2 =       (A+1.0) + (A-1.0)*c - sA;
            case (k)
                0: rbj_coef = b0 / a0;
                1: rbj_coef = b1 / a0;
                2: rbj_coef = b2 / a0;
                3: rbj_coef = a1 / a0;
                default: rbj_coef = a2 / a0;
            endcase
        end
    endfunction

    // ---------------- golden model (double) ----------------
    real gx1 = 0.0, gx2 = 0.0, gy1 = 0.0, gy2 = 0.0;
    task automatic model_reset;
        begin gx1 = 0.0; gx2 = 0.0; gy1 = 0.0; gy2 = 0.0; end
    endtask
    task automatic model_step(input integer x, input integer sel, output real y);
        integer s;
        begin
            s = (sel > 8) ? 4 : sel;
            y = tbl_coef(s,0)*x + tbl_coef(s,1)*gx1 + tbl_coef(s,2)*gx2
              - tbl_coef(s,3)*gy1 - tbl_coef(s,4)*gy2;
            gx2 = gx1; gx1 = x; gy2 = gy1; gy1 = y;
        end
    endtask

    // ---------------- dieu khien DUT ----------------
    task automatic reset_dut;
        begin
            @(negedge clk); rst_n = 1'b0; input_valid = 1'b0;
            repeat (3) @(negedge clk);
            rst_n = 1'b1;
            @(negedge clk);
            model_reset;
        end
    endtask

    // dua 1 mau, cho output_valid; glitch>=0: doi gain_sel ngay khi dang xu ly
    task automatic push(input integer x, input integer sel, input integer glitch,
                        output integer y);
        integer t;
        begin
            @(negedge clk);
            sample_in = x; gain_sel = sel; input_valid = 1'b1;
            @(negedge clk);
            input_valid = 1'b0;
            if (glitch >= 0) gain_sel = glitch;
            t = 1;
            while (output_valid !== 1'b1 && t < 100) begin @(negedge clk); t = t + 1; end
            check(t < 100, "timeout cho output_valid");
            y = sample_out;
            lat_cycles = t;
        end
    endtask

    // dua mau, so voi golden, cap nhat bad/maxerr
    task automatic step_cmp(input integer x, input integer sel, input integer glitch);
        integer y, e;
        real    ym;
        begin
            push(x, sel, glitch, y);
            model_step(x, sel, ym);
            e = iabs(y - clip24(ym));
            if (e > maxerr) maxerr = e;
            if (e > TOL_LSB) begin
                bad = bad + 1;
                if (bad <= 5) $display("    sai lech: x=%0d sel=%0d rtl=%0d golden=%0d", x, sel, y, clip24(ym));
            end
            last_y = y;
        end
    endtask

    // do gain 1 tan so bang sine-cosine correlation
    task automatic measure_tone(input real f, input real amp, input integer sel,
                                output real gdb);
        integer n, x, y;
        real w, ia, qa, aout;
        begin
            reset_dut;
            ia = 0.0; qa = 0.0; w = 2.0 * PI * f / FS;
            for (n = 0; n < SETTLE + NMEAS; n = n + 1) begin
                x = $rtoi($floor(amp * $sin(w*n) + 0.5));
                push(x, sel, -1, y);
                if (n >= SETTLE) begin
                    ia = ia + y * $cos(w*n);
                    qa = qa + y * $sin(w*n);
                end
            end
            aout = 2.0 * $sqrt(ia*ia + qa*qa) / NMEAS;
            gdb  = 20.0 * $log10(aout / amp);
        end
    endtask

    // ======================== CAC TEST ========================
    // --- 1. he so: doi chieu RBJ, b=a o 0 dB, cuc trong vong tron don vi
    task automatic t_coeff;
        integer sel, k, ok;
        real d, maxd;
        begin
            $display("[T1] Doi chieu bang he so Q5.27 voi cong thuc RBJ (real trong SV)");
            maxd = 0.0; ok = 1;
            for (sel = 0; sel <= 8; sel = sel + 1) begin
                for (k = 0; k < 5; k = k + 1) begin
                    d = tbl_coef(sel,k) - rbj_coef(sel,k);
                    if (d < 0.0) d = -d;
                    if (d > maxd) maxd = d;
                    if (d > 1.0/134217728.0) ok = 0;
                end
                // on dinh (Jury): |a2|<1, |a1|<1+a2
                check((tbl_coef(sel,4) < 1.0) && (tbl_coef(sel,4) > -1.0) &&
                      (tbl_coef(sel,3) < 1.0 + tbl_coef(sel,4)) &&
                      (tbl_coef(sel,3) > -(1.0 + tbl_coef(sel,4))),
                      "cuc ngoai vong tron don vi");
            end
            check(ok == 1, "he so lech RBJ > 1 LSB Q5.27");
            check((tbl_coef(4,0) == 1.0) && (tbl_coef(4,1) == tbl_coef(4,3)) &&
                  (tbl_coef(4,2) == tbl_coef(4,4)), "gain_sel=4 khong phai b=a (0 dB)");
            $display("     sai lech he so lon nhat so voi RBJ = %e (1 LSB Q5.27 = %e)",
                     maxd, 1.0/134217728.0);
        end
    endtask

    // --- 2. latency
    task automatic t_latency;
        integer y;
        begin
            $display("[T2] Latency");
            reset_dut;
            push(1000, 4, -1, y);
            $display("     LATENCY = %0d chu ky clock (input_valid -> output_valid), con lai %0d / %0d clk moi mau 48 kHz",
                     lat_cycles, SPACING - lat_cycles, SPACING);
            check(lat_cycles == EXPECTED_LATENCY, "latency khac gia tri du kien");
            check(lat_cycles < 1041, "latency vuot chu ky mau 48 kHz");
        end
    endtask

    // --- 3. reset giua chung
    task automatic t_reset;
        integer n, y, c;
        begin
            $display("[T3] Reset giua luc dang xu ly");
            reset_dut;
            for (n = 0; n < 50; n = n + 1) begin
                step_cmp(1000000, 8, -1);
            end
            // gui 1 mau roi reset khi dang MAC
            @(negedge clk); sample_in = 24'sd5000000; gain_sel = 4'd8; input_valid = 1'b1;
            @(negedge clk); input_valid = 1'b0;
            repeat (2) @(negedge clk);
            rst_n = 1'b0;
            c = 0;
            repeat (25) begin
                @(negedge clk);
                if (output_valid !== 1'b0) c = c + 1;
            end
            check(c == 0, "output_valid != 0 trong/ sau reset");
            rst_n = 1'b1; @(negedge clk);
            repeat (25) begin
                @(negedge clk);
                if (output_valid !== 1'b0) c = c + 1;
            end
            check(c == 0, "mau bi huy do reset van phat output_valid");
            model_reset; bad = 0; maxerr = 0;
            for (n = 0; n < 200; n = n + 1)
                step_cmp($rtoi($floor(1000000.0*$sin(2.0*PI*1000.0*n/FS) + 0.5)), 8, -1);
            check(bad == 0, "sau reset khong nhu trang thai moi");
            $display("     sau reset: sai lech lon nhat = %0d LSB", maxerr);
        end
    endtask

    // --- 4. impulse, 9 muc gain
    task automatic t_impulse;
        integer sel, n, x;
        begin
            $display("[T4] Impulse (x[0]=2^22), 9 muc gain, 3000 mau, so voi golden");
            for (sel = 0; sel <= 8; sel = sel + 1) begin
                reset_dut; bad = 0; maxerr = 0;
                for (n = 0; n < 3000; n = n + 1) begin
                    x = (n == 0) ? 4194304 : 0;
                    step_cmp(x, sel, -1);
                end
                check(bad == 0, "impulse lech golden > TOL_LSB");
                check(iabs(last_y) <= TOL_LSB, "impulse khong suy ve 0 (mat on dinh/limit cycle)");
                $display("     gain_sel=%0d: sai lech max = %0d LSB, y[2999] = %0d", sel, maxerr, last_y);
            end
        end
    endtask

    // --- 5. ma tran 9 gain x {100 Hz, 1 kHz, 10 kHz}
    task automatic t_matrix;
        integer sel, i;
        real f, g, th;
        real fl [0:2];
        begin
            fl[0] = 100.0; fl[1] = 1000.0; fl[2] = 10000.0;
            $display("[T5] Ma tran gain do (correlation) vs ly thuyet tu he so [dB]");
            $display("     sel  nom_dB |      100 Hz      |      1 kHz       |     10 kHz");
            for (sel = 0; sel <= 8; sel = sel + 1) begin
                $write("     %0d    %3d   ", sel, (sel-4)*3);
                for (i = 0; i < 3; i = i + 1) begin
                    f = fl[i];
                    measure_tone(f, 1000000.0, sel, g);
                    th = hdb(sel, f);
                    $write("| %7.3f (th %7.3f) ", g, th);
                    if ((g - th > TOL_DB) || (th - g > TOL_DB)) begin
                        check(0, "gain do lech ly thuyet > 0.05 dB");
                        $display("");
                        $display("       f=%0f sel=%0d do=%f ly_thuyet=%f", f, sel, g, th);
                    end else check(1, "ok");
                end
                $display("");
            end
        end
    endtask

    // --- 6. quet tan so, ghi CSV (sel = 0 va 8)
    task automatic t_sweep;
        integer fd, si, i, sel;
        real f, g, th, sp, e;
        real fl [0:21];
        begin
            fl[0]=20;   fl[1]=30;   fl[2]=50;   fl[3]=70;    fl[4]=100;  fl[5]=150;
            fl[6]=200;  fl[7]=250;  fl[8]=300;  fl[9]=400;   fl[10]=500; fl[11]=700;
            fl[12]=1000;fl[13]=1500;fl[14]=2000;fl[15]=3000; fl[16]=4000;fl[17]=6000;
            fl[18]=8000;fl[19]=10000;fl[20]=15000;fl[21]=20000;
            $display("[T6] Quet tan so 20 Hz..20 kHz -> freq_response_bass.csv");
            fd = $fopen("freq_response_bass.csv", "w");
            $fwrite(fd, "gain_sel,nominal_db,freq_hz,measured_db,theory_db,error_db\n");
            for (si = 0; si < 2; si = si + 1) begin
                sel = (si == 0) ? 0 : 8;
                for (i = 0; i < 22; i = i + 1) begin
                    f = fl[i];
                    measure_tone(f, 1000000.0, sel, g);
                    th = hdb(sel, f);
                    e  = g - th;
                    $fwrite(fd, "%0d,%0d,%0f,%f,%f,%f\n", sel, (sel-4)*3, f, g, th, e);
                    check((e < TOL_DB) && (e > -TOL_DB), "sweep: do lech ly thuyet > 0.05 dB");
                    sp = spec_db(f, (sel-4)*3.0);
                    if (sp < 999.0) begin
                        check((g - sp < TOL_SPEC) && (sp - g < TOL_SPEC),
                              "sweep: lech thong so danh nghia > 0.1 dB");
                    end
                end
            end
            $fclose(fd);
        end
    endtask

    // --- 7. multi-tone 100 Hz + 1 kHz + 10 kHz
    task automatic t_multitone;
        integer si, sel, n, x, y;
        real w1, w2, w3, i1, q1, i2, q2, i3, q3, g1, g2, g3, ym;
        begin
            $display("[T7] Multi-tone 100 Hz + 1 kHz + 10 kHz (moi thanh phan 3e5)");
            for (si = 0; si < 4; si = si + 1) begin
                sel = (si == 0) ? 0 : (si == 1) ? 2 : (si == 2) ? 6 : 8;
                reset_dut; bad = 0; maxerr = 0;
                i1 = 0; q1 = 0; i2 = 0; q2 = 0; i3 = 0; q3 = 0;
                w1 = 2.0*PI*100.0/FS; w2 = 2.0*PI*1000.0/FS; w3 = 2.0*PI*10000.0/FS;
                for (n = 0; n < SETTLE + NMEAS; n = n + 1) begin
                    x = $rtoi($floor(300000.0*($sin(w1*n) + $sin(w2*n) + $sin(w3*n)) + 0.5));
                    step_cmp(x, sel, -1);
                    if (n >= SETTLE) begin
                        i1 = i1 + last_y*$cos(w1*n); q1 = q1 + last_y*$sin(w1*n);
                        i2 = i2 + last_y*$cos(w2*n); q2 = q2 + last_y*$sin(w2*n);
                        i3 = i3 + last_y*$cos(w3*n); q3 = q3 + last_y*$sin(w3*n);
                    end
                end
                g1 = 20.0*$log10(2.0*$sqrt(i1*i1+q1*q1)/NMEAS/300000.0);
                g2 = 20.0*$log10(2.0*$sqrt(i2*i2+q2*q2)/NMEAS/300000.0);
                g3 = 20.0*$log10(2.0*$sqrt(i3*i3+q3*q3)/NMEAS/300000.0);
                check(bad == 0, "multi-tone lech golden > TOL_LSB");
                check((g1-hdb(sel,100.0) < 0.1) && (hdb(sel,100.0)-g1 < 0.1), "multi-tone: 100 Hz sai gain");
                check((g2-hdb(sel,1000.0) < 0.1) && (hdb(sel,1000.0)-g2 < 0.1), "multi-tone: 1 kHz sai gain");
                check((g3-hdb(sel,10000.0) < 0.1) && (hdb(sel,10000.0)-g3 < 0.1), "multi-tone: 10 kHz sai gain");
                $display("     sel=%0d: 100Hz %7.3f (th %7.3f) | 1k %7.3f (th %7.3f) | 10k %7.3f (th %7.3f) | sai lech max %0d LSB",
                         sel, g1, hdb(sel,100.0), g2, hdb(sel,1000.0), g3, hdb(sel,10000.0), maxerr);
            end
        end
    endtask

    // --- 8. gioi han du lieu signed / overflow / saturation
    task automatic t_overflow;
        integer n, x, nsat, sel, y;
        begin
            $display("[T8] Gioi han du lieu: +FS, -FS, sin full-scale +12 dB, Nyquist +-FS");
            // DC +FS, gain cao nhat
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 3000; n = n + 1) step_cmp(8388607, 8, -1);
            check(bad == 0, "DC +FS lech golden");
            $display("     DC +FS (sel=8): y_cuoi = %0d (max=8388607)", last_y);
            if (1) check(last_y == 8388607, "DC +FS +12 dB khong saturate ve +max");
            // DC -FS
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 3000; n = n + 1) step_cmp(-8388608, 8, -1);
            check(bad == 0, "DC -FS lech golden");
            $display("     DC -FS (sel=8): y_cuoi = %0d (min=-8388608)", last_y);
            if (1) check(last_y == -8388608, "DC -FS +12 dB khong saturate ve -min");
            // sin full-scale, gain 0 / 4 / 8
            for (sel = 0; sel <= 8; sel = sel + 4) begin
                reset_dut; bad = 0; maxerr = 0; nsat = 0;
                for (n = 0; n < 4000; n = n + 1) begin
                    x = $rtoi($floor(8388607.0*$sin(2.0*PI*SAT_F*n/FS) + 0.5));
                    step_cmp(x, sel, -1);
                    if (last_y == 8388607 || last_y == -8388608) nsat = nsat + 1;
                end
                check(bad == 0, "sin full-scale: lech golden (wrap-around/dao dau?)");
                if (sel == 8) check(nsat > 0, "sin full-scale +12 dB: khong co saturation");
                $display("     sin %0.0f Hz full-scale, sel=%0d: so mau bao hoa = %0d, sai lech max = %0d LSB",
                         SAT_F, sel, nsat, maxerr);
            end
            // Nyquist +-FS (kich thich manh nhat cho cac he so b)
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 2000; n = n + 1) step_cmp((n % 2) ? 8388607 : -8388608, 8, -1);
            check(bad == 0, "day +-FS (Nyquist) lech golden");
            $display("     day +-FS luan phien, sel=8: sai lech max = %0d LSB", maxerr);
            // ngau nhien full-scale
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 2000; n = n + 1) begin
                x = $random;
                x = $signed(x[23:0]);             // ngau nhien signed 24 bit
                step_cmp(x, 8, -1);
            end
            check(bad == 0, "ngau nhien full-scale lech golden");
            $display("     2000 mau ngau nhien full-scale, sel=8: sai lech max = %0d LSB", maxerr);
        end
    endtask

    // --- 9. handshake o dung nhip 48 kHz
    task automatic t_handshake;
        integer n, c0, sel, x, e;
        real ym;
        begin
            $display("[T9] Handshake va dung nhip 48 kHz (%0d clk/mau), 200 mau", SPACING);
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 200; n = n + 1) begin
                sel = (n / 20) % 9;
                x = $rtoi($floor(400000.0*$sin(2.0*PI*100.0*n/FS) + 400000.0*$sin(2.0*PI*1000.0*n/FS) + 0.5));
                c0 = mon_cnt;
                @(negedge clk); sample_in = x; gain_sel = sel; input_valid = 1'b1;
                @(negedge clk); input_valid = 1'b0;
                repeat (SPACING - 2) @(negedge clk);
                check(mon_cnt == c0 + 1, "moi input_valid phai cho dung 1 output_valid");
                model_step(x, sel, ym);
                e = iabs(mon_last - clip24(ym));
                if (e > maxerr) maxerr = e;
                if (e > TOL_LSB) bad = bad + 1;
            end
            check(bad == 0, "handshake 48 kHz: lech golden");
            $display("     200 mau vao -> %0d mau ra, sai lech max = %0d LSB", 200, maxerr);
        end
    endtask

    // --- 10. doi gain khi dang xu ly (chot he so tai ranh gioi mau)
    task automatic t_gain_change;
        integer n, x, sel, glitch;
        begin
            $display("[T10] Doi gain_sel ngay sau input_valid (he so phai chot nguyen bo)");
            reset_dut; bad = 0; maxerr = 0;
            for (n = 0; n < 600; n = n + 1) begin
                sel    = n % 9;
                glitch = (sel + 3) % 9;
                x = $rtoi($floor(300000.0*($sin(2.0*PI*100.0*n/FS) + $sin(2.0*PI*1000.0*n/FS) + $sin(2.0*PI*10000.0*n/FS)) + 0.5));
                step_cmp(x, sel, glitch);
            end
            check(bad == 0, "doi gain giua chung gay lech/glitch");
            $display("     sai lech max = %0d LSB", maxerr);
        end
    endtask

    // --- 11. gain_sel ngoai mien (9..15) => 0 dB
    task automatic t_gain_range;
        integer sel, n;
        begin
            $display("[T11] gain_sel = 9..15 phai ep ve 0 dB (sel=4)");
            for (sel = 9; sel <= 15; sel = sel + 1) begin
                reset_dut; bad = 0; maxerr = 0;
                for (n = 0; n < 300; n = n + 1)
                    step_cmp($rtoi($floor(1000000.0*$sin(2.0*PI*1000.0*n/FS) + 0.5)), sel, -1);
                check(bad == 0, "gain_sel ngoai mien khong tuong duong 0 dB");
            end
            $display("     OK (sai lech max sel=15: %0d LSB)", maxerr);
        end
    endtask

    // ======================== CHUONG TRINH CHINH ========================
    initial begin
        $display("======== tb_bass_eq : bat dau ========");
        repeat (5) @(negedge clk);
        t_coeff;
        t_latency;
        t_reset;
        t_impulse;
        t_matrix;
        t_sweep;
        t_multitone;
        t_overflow;
        t_handshake;
        t_gain_change;
        t_gain_range;
        check(pulse_err == 0, "output_valid keo dai hon 1 chu ky");
        $display("--------------------------------------------");
        $display("Tong so check: %0d, loi: %0d, latency = %0d clk", checks, errors, EXPECTED_LATENCY);
        if (errors == 0) $display("TB_BASS_EQ: PASS");
        else             $display("TB_BASS_EQ: FAIL (%0d loi)", errors);
        $finish;
    end
endmodule
