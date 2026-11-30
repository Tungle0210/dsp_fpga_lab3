`timescale 1ns/1ps

module tb_treble_eq;
    localparam int LATENCY = 3;
    localparam int MAX_PCM = 8388607;
    localparam int MIN_PCM = -8388608;
    localparam int WINDOW = 480;
    localparam real PI = 3.141592653589793;
    localparam real FS = 48000.0;

    logic clk = 0;
    logic rst_n = 0;
    logic input_valid = 0;
    logic signed [23:0] sample_in = 0;
    logic [3:0] gain_sel = 4;
    logic output_valid;
    logic signed [23:0] sample_out;
    treble_eq dut (.*);
    always #10 clk = ~clk;

    bit expected_valid [0:LATENCY];
    real expected_pcm [0:LATENCY];
    real x1, x2, y1, y2;
    real b0 [0:8], b1 [0:8], b2 [0:8], a1 [0:8], a2 [0:8];
    int checked_samples = 0;
    int positive_clips = 0;
    int negative_clips = 0;
    int cycle = 0;
    int response_file;
    real worst_error_db = 0.0;

    function automatic real abs_real(input real value);
        return value < 0.0 ? -value : value;
    endfunction

    function automatic real db(input real ratio);
        return 20.0 * $ln(ratio) / $ln(10.0);
    endfunction

    // Derive the floating-point reference from the high-shelf design equations.
    // The reference does not read the DUT's Q5.27 lookup table.
    task automatic init_reference;
        real a, c, beta, a0;
        c = $cos(2.0 * PI * 4000.0 / FS);
        for (int sel = 0; sel < 9; sel++) begin
            a = 10.0 ** ((3.0 * (sel - 4)) / 40.0);
            beta = $sqrt(2.0 * a) * $sin(2.0 * PI * 4000.0 / FS);
            a0 = (a + 1.0) - (a - 1.0) * c + beta;
            b0[sel] = a * ((a + 1.0) + (a - 1.0) * c + beta) / a0;
            b1[sel] = -2.0 * a * ((a - 1.0) + (a + 1.0) * c) / a0;
            b2[sel] = a * ((a + 1.0) + (a - 1.0) * c - beta) / a0;
            a1[sel] = 2.0 * ((a - 1.0) - (a + 1.0) * c) / a0;
            a2[sel] = ((a + 1.0) - (a - 1.0) * c - beta) / a0;
        end
    endtask

    function automatic real reference_db(input int sel, input int hz);
        real w, nr, ni, dr, di;
        w = 2.0 * PI * hz / FS;
        nr = b0[sel] + b1[sel] * $cos(w) + b2[sel] * $cos(2.0 * w);
        ni = -b1[sel] * $sin(w) - b2[sel] * $sin(2.0 * w);
        dr = 1.0 + a1[sel] * $cos(w) + a2[sel] * $cos(2.0 * w);
        di = -a1[sel] * $sin(w) - a2[sel] * $sin(2.0 * w);
        return db($sqrt((nr * nr + ni * ni) / (dr * dr + di * di)));
    endfunction

    task automatic reset_filter;
        @(negedge clk);
        rst_n = 0;
        input_valid = 0;
        sample_in = 0;
        gain_sel = 4;
        x1 = 0.0;
        x2 = 0.0;
        y1 = 0.0;
        y2 = 0.0;
        for (int i = 0; i <= LATENCY; i++) begin
            expected_valid[i] = 0;
            expected_pcm[i] = 0.0;
        end
        @(posedge clk);
        #1;
        if (output_valid !== 1'b0 || sample_out !== 24'sd0)
            $fatal(1, "FAIL reset did not clear output and valid");
        rst_n = 1;
    endtask

    task automatic tick(input bit valid, input int pcm, input logic [3:0] setting);
        int sel;
        real y;
        @(negedge clk);
        input_valid = valid;
        sample_in = 24'(pcm);
        gain_sel = setting;
        for (int i = LATENCY; i > 0; i--) begin
            expected_valid[i] = expected_valid[i - 1];
            expected_pcm[i] = expected_pcm[i - 1];
        end
        expected_valid[0] = valid;
        if (valid) begin
            sel = setting <= 4'd8 ? int'(setting) : 4;
            y = b0[sel] * pcm + b1[sel] * x1 + b2[sel] * x2 - a1[sel] * y1 - a2[sel] * y2;
            x2 = x1;
            x1 = real'(pcm);
            y2 = y1;
            if (y > 67108863.96875)
                y = 67108863.96875;
            else if (y < -67108864.0)
                y = -67108864.0;
            y1 = y;
            expected_pcm[0] = y;
        end
        @(posedge clk);
        #1;
        cycle++;
        if (output_valid !== expected_valid[LATENCY])
            $fatal(1, "FAIL valid alignment at cycle %0d, expected %b got %b",
                   cycle, expected_valid[LATENCY], output_valid);
        if (output_valid) begin
            checked_samples++;
            y = expected_pcm[LATENCY];
            if ($isunknown(sample_out))
                $fatal(1, "FAIL unknown PCM at cycle %0d", cycle);
            if (y > real'(MAX_PCM) + 1.0) begin
                if (sample_out !== 24'sh7f_ffff)
                    $fatal(1, "FAIL positive saturation at cycle %0d", cycle);
                positive_clips++;
            end else if (y < real'(MIN_PCM) - 1.0) begin
                if (sample_out !== 24'sh80_0000)
                    $fatal(1, "FAIL negative saturation at cycle %0d", cycle);
                negative_clips++;
            end else if (abs_real(real'($signed(sample_out)) - y) > 2.0) begin
                $fatal(1, "FAIL PCM at cycle %0d: expected %f got %0d", cycle, y, sample_out);
            end
        end
    endtask

    // A single-tone sweep or a 100 Hz + 1 kHz + 10 kHz simultaneous input.
    // The reference measures H(e^jw), while the DUT gain is from I/Q correlation.
    task automatic measure(input int sel, input int hz, input bit multi);
        real phase, tone, xi, xq, yi, yq, real_in, real_out;
        real measured, expected, error_db;
        int stimulus [0:WINDOW-1];
        int index_out, pcm;
        reset_filter();
        xi = 0.0;
        xq = 0.0;
        yi = 0.0;
        yq = 0.0;
        for (int n = 0; n < 2 * WINDOW + LATENCY; n++) begin
            if (n < 2 * WINDOW) begin
                if (multi)
                    tone = 0.05 * ($sin(2.0 * PI * 100 * n / FS) +
                                   $sin(2.0 * PI * 1000 * n / FS) +
                                   $sin(2.0 * PI * 10000 * n / FS));
                else
                    tone = 0.10 * $sin(2.0 * PI * hz * n / FS);
                pcm = $rtoi(8388608.0 * tone);
                if (n >= WINDOW)
                    stimulus[n - WINDOW] = pcm;
                tick(1, pcm, 4'(sel));
            end else begin
                tick(0, 0, 4'(sel));
            end
            index_out = n - LATENCY - WINDOW;
            if (index_out >= 0) begin
                if (sample_out == 24'sh7f_ffff || sample_out == 24'sh80_0000)
                    $fatal(1, "FAIL clipping invalidates gain measurement");
                phase = 2.0 * PI * hz * index_out / FS;
                real_in = real'(stimulus[index_out]);
                real_out = real'($signed(sample_out));
                xi += real_in * $cos(phase);
                xq += real_in * $sin(phase);
                yi += real_out * $cos(phase);
                yq += real_out * $sin(phase);
            end
        end
        if (xi * xi + xq * xq < 1.0 || yi * yi + yq * yq < 1.0)
            $fatal(1, "FAIL correlation amplitude too low");
        measured = db($sqrt((yi * yi + yq * yq) / (xi * xi + xq * xq)));
        expected = reference_db(sel, hz);
        error_db = abs_real(measured - expected);
        if (error_db > 1.0)
            $fatal(1, "FAIL gain sel=%0d Hz=%0d measured=%f expected=%f", sel, hz, measured, expected);
        if (error_db > worst_error_db)
            worst_error_db = error_db;
        $fdisplay(response_file, "%0s,%0d,%0d,%0d,%.8f,%.8f,%.8f",
                  multi ? "multi" : "single", sel, (sel - 4) * 3, hz, measured, expected, error_db);
    endtask

    initial begin : run_tests
        int frequencies [0:7];
        frequencies[0] = 100;
        frequencies[1] = 1000;
        frequencies[2] = 2000;
        frequencies[3] = 4000;
        frequencies[4] = 8000;
        frequencies[5] = 10000;
        frequencies[6] = 16000;
        frequencies[7] = 20000;
        init_reference();
        response_file = $fopen("treble_response.csv", "w");
        if (response_file == 0)
            $fatal(1, "FAIL could not open treble_response.csv");
        $fdisplay(response_file, "stimulus,gain_sel,gain_setting_db,frequency_hz,measured_db,reference_db,abs_error_db");
        $dumpfile("tv2_treble.vcd");
        $dumpvars(1, tb_treble_eq);
        $dumpvars(1, dut);

        reset_filter();
        tick(1, 838860, 4'd8);
        // Idle-cycle gain changes and one impulse tail with valid bubbles.
        for (int i = 0; i < 72; i++) begin
            tick(0, MAX_PCM, 4'd0);
            tick(1, 0, 4'd8);
        end
        repeat (LATENCY) tick(0, 0, 4'd2);
        $display("PASS impulse, valid bubbles and gain changes while idle");

        reset_filter();
        for (int i = 0; i < 48; i++) begin
            // Update the gain every accepted sample to expose mixed coefficients.
            tick(1, ((i % 2 == 0) ? 1 : -1) * (100000 + 12000 * i), 4'(i % 9));
        end
        repeat (LATENCY) tick(0, 0, 4'd8);
        $display("PASS consecutive samples at II=1, coefficient update and latency=%0d cycles", LATENCY);

        reset_filter();
        for (int i = 9; i <= 15; i++) begin
            tick(1, MAX_PCM, 4'(i));
            tick(1, MIN_PCM, 4'(i));
        end
        repeat (LATENCY) tick(0, 0, 4'd4);
        $display("PASS PCM endpoints and all invalid gain selectors with unity fallback");

        reset_filter();
        for (int i = 0; i < 16; i++)
            tick(1, i % 2 == 0 ? MAX_PCM : MIN_PCM, 4'd8);
        repeat (LATENCY) tick(0, 0, 4'd8);
        if (positive_clips == 0 || negative_clips == 0)
            $fatal(1, "FAIL no coverage of both PCM saturation rails");
        $display("PASS clipping at both rails (+%0d/-%0d samples)", positive_clips, negative_clips);

        tick(1, MIN_PCM, 4'd8);
        tick(1, MAX_PCM, 4'd8);
        reset_filter();
        repeat (LATENCY + 1) tick(0, 0, 4'd8);
        tick(1, 0, 4'd8);
        repeat (LATENCY) tick(0, 0, 4'd8);
        $display("PASS reset flushes pending samples and clears IIR history");
        $dumpoff;

        reset_filter();
        for (int i = 0; i < 12; i++) begin
            tick(1, i * 123456 - 765432, 4'd7);
            repeat ((i % 3 == 2 ? 1041 : 1042) - 1) tick(0, 0, 4'd7);
        end
        $display("PASS 48 kHz valid schedule at 50 MHz (1042/1042/1041 clocks)");

        for (int sel = 0; sel < 9; sel++)
            for (int i = 0; i < 8; i++)
                measure(sel, frequencies[i], 0);
        measure(8, 100, 1);
        measure(8, 1000, 1);
        measure(8, 10000, 1);
        $fclose(response_file);
        $display("PASS 72 single-tone and 3 multi-tone measurements, max abs error %.8f dB", worst_error_db);
        $display("PASS tb_treble_eq: 7 test groups, %0d checked output samples", checked_samples);
        $finish;
    end
endmodule
