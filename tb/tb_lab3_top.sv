`timescale 1ns/1ps
module tb_lab3_top;
    bit test_pass=0;
    logic CLOCK_50=0;
    logic [3:0] KEY=4'b1110;
    logic [9:0] SW=0;
    logic AUD_ADCDAT=0;
    wire [9:0] LEDR;
    wire AUD_XCK,AUD_BCLK,AUD_DACLRCK,AUD_ADCLRCK,AUD_DACDAT,FPGA_I2C_SCLK;
    tri1 FPGA_I2C_SDAT;
    bit ack_enable=1;
    bit fault_mode=0;
    lab3_top #(.DEBOUNCE_CYCLES(4)) dut(.*);
    always #10 CLOCK_50=~CLOCK_50;
    // ACK-only codec model. Actual config sequencer and I2C master run unchanged.
    assign FPGA_I2C_SDAT=(ack_enable && dut.u_cfg.u_i2c.state==5) ? 1'b0 : 1'bz;
    `include "eq_reference.svh"
    int drive_slot=-1,read_slot=-1,frame=-1,rx_index=0;
    bit drive_lr=1,read_lr=1;
    int sent_l[0:4095],sent_r[0:4095],expected_dac[0:4095];
    bit expected_valid[0:4095],expected_exact[0:4095];
    bit exact_frame;
    int tx_l,tx_r,expected_frame,raw_checks=0,dac_checks=0,eq_checks=0;
    int eq_expected[$];
    logic [47:0] rx_expected[$];
    time last_frame=0;
    time last_bclk_fall=0;
    int periods=0;
    always @(negedge AUD_BCLK) last_bclk_fall=$time;
    // Validate the periodic launch enable used in the SDC event-clock model.
    always @(AUD_DACDAT or AUD_DACLRCK) begin
        #0;
        if(dut.rst_audio && $time!=last_bclk_fall)
            $fatal(1,"DAC/LR launch outside falling BCLK enable");
    end
    function automatic int stimulus(input int n);
        // Unique signed frame identities; exercises all 24 payload bits over time.
        return $signed(24'((n*7919)^24'h853217));
    endfunction
    always @(negedge dut.rst_audio) begin
        drive_slot=-1;read_slot=-1;drive_lr=1;read_lr=1;frame=-1;rx_index=0;
        AUD_ADCDAT=0;last_frame=0;
        for(int i=0;i<4096;i++) begin expected_valid[i]=0;expected_dac[i]=0;end
        eq_expected.delete();rx_expected.delete();reference_reset();
    end
    // External codec serializer: infer slots only from BCLK and LRCLK pins.
    always @(negedge AUD_BCLK) if(dut.rst_audio) begin
        #1;
        if(AUD_ADCLRCK!=drive_lr) begin
            drive_lr=AUD_ADCLRCK;drive_slot=0;
            if(!drive_lr) begin
                frame++;
                sent_l[frame]=stimulus(frame);
                sent_r[frame]=$signed(24'(~stimulus(frame+17)));
            end
        end else if(drive_slot>=0) drive_slot++;
        if(drive_slot>=1 && drive_slot<=24 && frame>=0)
            AUD_ADCDAT=drive_lr ? (sent_r[frame] >> (24-drive_slot)) & 1 : (sent_l[frame] >> (24-drive_slot)) & 1;
        else AUD_ADCDAT=0;
    end
    // Independently decode DAC serial pins and compare complete stereo frames.
    always @(posedge AUD_BCLK) if(dut.rst_audio) begin
        #2;
        if(AUD_ADCLRCK!==AUD_DACLRCK) $fatal(1,"ADC/DAC LRCLK phase mismatch");
        if(AUD_DACLRCK!=read_lr) begin
            if(read_slot>=0 && read_slot!=31) $fatal(1,"slot length %0d !=32",read_slot+1);
            read_lr=AUD_DACLRCK;read_slot=0;
            if(!read_lr) begin
                tx_l=0;tx_r=0;
                expected_frame=expected_valid[frame] ? expected_dac[frame] : 0;
                exact_frame=expected_valid[frame] && expected_exact[frame];
                if(last_frame!=0) begin
                    if($time-last_frame<20832 || $time-last_frame>20835) $fatal(1,"not 48kHz");
                    periods++;
                end
                last_frame=$time;
            end
        end else if(read_slot>=0) read_slot++;
        if(read_slot==0 && AUD_DACDAT!==0) $fatal(1,"I2S delay bit");
        if(read_slot>=1 && read_slot<=24) begin
            if(!read_lr) tx_l=(tx_l<<1)|AUD_DACDAT;
            else tx_r=(tx_r<<1)|AUD_DACDAT;
        end
        if(read_slot>24 && AUD_DACDAT!==0) $fatal(1,"nonzero I2S padding");
        if(read_lr && read_slot==24 && frame>=0 && !fault_mode) begin
            if(exact_frame && (24'(tx_l)!==24'(expected_frame) || 24'(tx_r)!==24'(expected_frame)))
                $fatal(1,"bypass DAC is not bit exact");
            if(absr(real'($signed(24'(tx_l)))-expected_frame)>32 ||
               absr(real'($signed(24'(tx_r)))-expected_frame)>32)
                $fatal(1,"DAC frame %0d expected %0d got L=%0d R=%0d",frame,expected_frame,$signed(24'(tx_l)),$signed(24'(tx_r)));
            if(tx_l!==tx_r) $fatal(1,"DAC L/R differ");
            dac_checks++;
        end
    end
    // Match every raw stereo frame against the external serializer's sequence.
    always @(posedge AUD_XCK) if(dut.rst_audio && dut.rx_frame_valid) begin
        if(dut.rx_left!==24'(sent_l[rx_index]) || dut.rx_right!==24'(sent_r[rx_index]))
            $fatal(1,"RX frame %0d stereo/bit order mismatch",rx_index);
        if(dut.ready_audio) rx_expected.push_back({24'(sent_l[rx_index]),24'(sent_r[rx_index])});
        raw_checks++;rx_index++;
    end
    always @(posedge CLOCK_50) if(dut.running && !fault_mode) begin
        if(dut.rx_dst_valid) begin
            int y;
            logic [47:0] stereo;
            if(rx_expected.size()==0) $fatal(1,"RX CDC duplicate");
            stereo=rx_expected.pop_front();
            if(dut.rx_dst_data!==stereo) $fatal(1,"RX CDC drop/reorder/atomicity");
            reference_step($signed(dut.rx_dst_data[47:24]),dut.gain_bass,dut.gain_mid,dut.gain_treble,y);
            if(dut.bypass) y=$signed(dut.rx_dst_data[47:24]);
            expected_valid[frame+1]=1;expected_dac[frame+1]=y;expected_exact[frame+1]=dut.bypass;
            eq_expected.push_back(y);
        end
        if(dut.eq_valid) begin
            int y;
            if(eq_expected.size()==0) $fatal(1,"duplicate EQ output");
            y=eq_expected.pop_front();
            if(absr(real'($signed(dut.eq_out))-y)>32) $fatal(1,"EQ ordering/value mismatch");
            eq_checks++;
        end
        if(LEDR[5]) $fatal(1,"nominal 48k stream overrun");
    end
    task automatic press(input int key);
        @(negedge CLOCK_50);KEY[key]=0;
        repeat(12) @(negedge CLOCK_50);
        KEY[key]=1;repeat(12) @(negedge CLOCK_50);
    endtask
    task automatic frames(input int n);
        repeat(n) @(negedge AUD_DACLRCK);
        @(negedge CLOCK_50);
    endtask
    task automatic reset_board;
        @(negedge CLOCK_50);KEY[0]=0;
        repeat(12) @(negedge CLOCK_50);KEY[0]=1;
    endtask
    initial begin
        reference_init();reference_reset();
        for(int i=0;i<4096;i++) expected_valid[i]=0;
        repeat(12) @(negedge CLOCK_50);KEY[0]=1;
        wait(dut.codec_done);frames(20);
        if(dut.codec_error || !LEDR[8] || !LEDR[9]) $fatal(1,"startup status");
        // Bypass makes the PCM identity test bit-exact (checked again below).
        press(3);if(!LEDR[4]) $fatal(1,"KEY3 bypass");
        frames(300);
        SW[1:0]=0;repeat(5) @(negedge CLOCK_50);press(1);
        SW[1:0]=1;repeat(5) @(negedge CLOCK_50);press(2);
        SW[1:0]=2;repeat(5) @(negedge CLOCK_50);press(1);
        if({dut.gain_bass,dut.gain_mid,dut.gain_treble}!==12'h535 || LEDR[3:0]!=5) $fatal(1,"independent gain/LED mapping");
        // Avoid clipping while checking live boosted filters: stimulus remains
        // full-scale, so retain bypass here; chain TB measures linear response.
        frames(300);press(3);frames(150);
        reset_board();wait(dut.codec_done);frames(150);
        // Remove PLL lock; both mailbox domains must reset, then reconfigure.
        dut.u_audio_pll.allow_lock=0;
        repeat(12) @(negedge CLOCK_50);
        if(dut.rst_sys || dut.rst_audio || LEDR[8]) $fatal(1,"PLL unlock reset");
        dut.u_audio_pll.allow_lock=1;wait(dut.codec_done);frames(150);
        $display("PASS I2S RX/DAC stereo, 48kHz, controls, reset and PLL relock raw=%0d DAC=%0d EQ=%0d periods=%0d",raw_checks,dac_checks,eq_checks,periods);
        // Deliberate stream fault: mailbox cannot take a result for four frames.
        // Repeated DAC data is allowed only in this fault window and MUST alarm.
        fault_mode=1;force dut.tx_busy=1'b1;frames(4);
        if(!dut.tx_queue_overrun || !dut.tx_underrun || !LEDR[5])
            $fatal(1,"TX backpressure loss not reported");
        release dut.tx_busy;
        reset_board();wait(dut.codec_done);fault_mode=0;frames(20);
        if(LEDR[5]) $fatal(1,"sticky diagnostics did not reset");
        $display("PASS TX blocked four frames: queue overrun + deadline underrun detected; reset recovers");
        // A real NACK must stop configuration and keep DAC silent.
        ack_enable=0;reset_board();wait(dut.codec_error);frames(12);
        if(LEDR[8] || !LEDR[6] || dut.eq_valid) $fatal(1,"codec error gating");
        $display("PASS tb_lab3_top codec NACK prevents audio startup");
        test_pass=1;
        $finish;
    end
    initial begin #100000000; $fatal(1,"top timeout");end
endmodule
