`timescale 1ns/1ps
module tb_equalizer_chain;
    bit test_pass=0;
    logic clk=0,rst_n=0,input_valid=0,bypass=0;
    logic signed [23:0] sample_in=0;
    logic [3:0] gain_bass=4,gain_mid=4,gain_treble=4;
    wire busy,overrun,output_valid;
    wire signed [23:0] sample_out;
    equalizer_chain dut(.*);
    always #10 clk=~clk;
    `include "eq_reference.svh"
    int expected, accepted=0, checked=0, age=0, latency=0, clips=0, csv;
    bit pending=0, exact=0;
    int last_output;
    always @(posedge clk) begin
        if(!rst_n) begin pending=0;age=0;end
        else begin
            if(input_valid && !busy) begin
                if(pending) $fatal(1,"scoreboard already occupied");
                reference_step(sample_in,gain_bass,gain_mid,gain_treble,expected);
                exact=bypass;
                if(bypass) expected=sample_in;
                pending=1;age=0;accepted++;
            end else if(pending) age++;
            #1;
            if(output_valid) begin
                if(!pending || $isunknown(sample_out)) $fatal(1,"unexpected/unknown output");
                if((exact && sample_out!==24'(expected)) ||
                   (!exact && absr(real'($signed(sample_out))-expected)>32.0))
                    $fatal(1,"sample %0d expected=%0d actual=%0d bypass=%b",checked,expected,sample_out,exact);
                if(latency==0) latency=age;
                if(age!=latency) $fatal(1,"variable transaction latency %0d != %0d",age,latency);
                last_output=sample_out;
                if(sample_out==24'sh7fffff || sample_out==24'sh800000) clips++;
                checked++;pending=0;
            end
        end
    end
    task automatic reset_dut;
        @(negedge clk);rst_n=0;input_valid=0;
        reference_reset();repeat(4) @(negedge clk);rst_n=1;
        repeat(2) @(negedge clk);
        if(busy || output_valid || overrun) $fatal(1,"reset failed");
    endtask
    task automatic send(input int x,gb,gm,gt,input bit bp,glitch=0,early=0);
        @(negedge clk);
        if(busy) $fatal(1,"stimulus violated ready");
        sample_in=24'(x);gain_bass=4'(gb);gain_mid=4'(gm);gain_treble=4'(gt);bypass=bp;input_valid=1;
        @(negedge clk);input_valid=0;
        if(glitch) begin gain_bass=0;gain_mid=8;gain_treble=0;bypass=!bp;sample_in=~sample_in;end
        if(early) begin input_valid=1;@(negedge clk);input_valid=0;end
        wait(output_valid);@(negedge clk);
    endtask
    task automatic measure(input int gb,gm,gt,hz,input bit multi);
        real xi,xq,yi,yq,phase,tone,measured,theory;
        int x;
        reset_dut();xi=0;xq=0;yi=0;yq=0;
        for(int n=0;n<5760;n++) begin
            tone=multi ? ($sin(2*PI*100*n/48000.0)+$sin(2*PI*1000*n/48000.0)+$sin(2*PI*10000*n/48000.0)) : $sin(2*PI*hz*n/48000.0);
            x=$rtoi(120000.0*tone);
            send(x,gb,gm,gt,0);
            if(n>=960) begin
                if(absr(last_output)>8388500) $fatal(1,"clipping in linear measurement");
                phase=2*PI*hz*n/48000.0;
                xi+=x*$cos(phase);xq+=x*$sin(phase);
                yi+=last_output*$cos(phase);yq+=last_output*$sin(phase);
            end
        end
        measured=10*$ln((yi*yi+yq*yq)/(xi*xi+xq*xq))/$ln(10.0);
        theory=response_db(gb,gm,gt,hz);
        if(absr(measured-theory)>0.1) $fatal(1,"response mismatch %f vs %f",measured,theory);
        $fdisplay(csv,"%0d,%0d,%0d,%0d,%b,%f,%f",gb,gm,gt,hz,multi,measured,theory);
    endtask
    initial begin
        reference_init();reset_dut();
        csv=$fopen("chain_response.csv","w");
        $fdisplay(csv,"bass,mid,treble,hz,multi,measured_db,rbj_db");
        for(int g=0;g<16;g++) begin
            reset_dut();
            send(0,g,g,g,0,1);
            send(123456,g,g,g,1,1);
            send(-765432,g,g,g,1,1);
            for(int n=0;n<300;n++) send(n==0 ? 100000 : 0,g,g,g,0,1);
        end
        reset_dut();send(8388607,4,4,4,0);send(-8388608,4,4,4,0);
        for(int n=0;n<2000;n++) send(n%2 ? -8388608 : 8388607,8,8,8,0);
        if(clips==0) $fatal(1,"no clipping coverage");
        reset_dut();send(123,4,4,4,1,1,1);
        if(!overrun) $fatal(1,"busy rejection not reported");
        // A valid presented on the completion edge still sees busy=1 and is
        // rejected; the following edge with busy=0 is the acceptance boundary.
        reset_dut();
        @(negedge clk);input_valid=1;sample_in=17;bypass=1;
        @(negedge clk);input_valid=0;
        wait(dut.treble_valid);@(negedge clk);input_valid=1;sample_in=19;
        @(negedge clk);
        if(!overrun || busy || !output_valid) $fatal(1,"completion-edge rejection");
        @(negedge clk);input_valid=0;
        wait(output_valid);@(negedge clk);
        if(last_output!=19) $fatal(1,"first ready edge not accepted");
        reset_dut();
        for(int n=0;n<600;n++) send($rtoi(100000*$sin(2*PI*1000*n/48000.0)),n%9,(n+3)%9,(n+6)%9,n%3==0,1);
        // Peaking EQ DC is near unity, not +12 dB. Quantized coefficient
        // mismatch accounts for a few PCM LSB at full scale; test both signs.
        for(int sign=0;sign<2;sign++) begin
            reset_dut();
            for(int n=0;n<3000;n++) send(sign ? -8388608 : 8388607,4,8,4,0);
            if(absr(real'(last_output)-(sign ? -8388608 : 8388607))>8) $fatal(1,"Mid DC not unity");
        end
        // Abort a real transaction before it can complete.
        reset_dut();@(negedge clk);input_valid=1;sample_in=789;
        @(negedge clk);input_valid=0;repeat(3) @(negedge clk);
        reset_dut();repeat(40) @(negedge clk);
        if(output_valid || busy) $fatal(1,"aborted transaction survived reset");
        send(789,4,4,4,1);
        $display("PASS protocol/bypass/gain snapshot/reset/clipping latency=%0d cycles",latency);
        for(int band=0;band<3;band++)
            for(int g=0;g<9;g++)
                for(int f=0;f<3;f++) measure(band==0?g:4,band==1?g:4,band==2?g:4,f==0?100:f==1?1000:10000,0);
        for(int f=0;f<3;f++) measure(8,8,8,f==0?100:f==1?1000:10000,1);
        $fclose(csv);
        $display("PASS tb_equalizer_chain accepted=%0d checked=%0d (one reset-aborted), 84 response measurements",accepted,checked);
        if(accepted!=checked+1) $fatal(1,"lost/duplicate transaction count");
        test_pass=1;
        $finish;
    end
    initial begin #1000000000; $fatal(1,"chain timeout"); end
endmodule
