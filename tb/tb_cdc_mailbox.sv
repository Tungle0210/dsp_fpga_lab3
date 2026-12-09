`timescale 1ns/1ps
module tb_cdc_mailbox;
    bit test_pass=0;
    logic src_clk=0,dst_clk=0,src_rst_n=0,dst_rst_n=0,src_valid=0;
    logic [47:0] src_data=0;
    wire src_busy,src_overrun,dst_valid;
    wire [47:0] dst_data;
    cdc_mailbox dut(.*);
    always #7 src_clk=~src_clk;
    always #11 dst_clk=~dst_clk;
    logic [47:0] expected[$];
    int accepted=0,checked=0;
    always @(posedge src_clk) if(src_rst_n && src_valid && !src_busy) begin
        expected.push_back(src_data);accepted++;
    end
    always @(posedge dst_clk) begin
        #1;
        if(dst_rst_n && dst_valid) begin
            logic [47:0] word_expected;
            if(expected.size()==0) $fatal(1,"unsolicited mailbox transfer");
            word_expected=expected.pop_front();
            if(dst_data!==word_expected) $fatal(1,"mailbox atomicity/order");
            checked++;
        end
    end
    task automatic send_word(input int n);
        wait(!src_busy);@(negedge src_clk);
        src_data={24'(n*7919),24'(~n)};src_valid=1;
        @(negedge src_clk);src_valid=0;
        // Data may change after sending; held bus must remain immutable.
        src_data=~src_data;
    endtask
    initial begin
        repeat(3) @(negedge src_clk);src_rst_n=1;dst_rst_n=1;
        for(int n=0;n<10000;n++) begin
            send_word(n);
            repeat(n%5) @(negedge src_clk);
        end
        wait(!src_busy);repeat(4) @(negedge dst_clk);
        if(checked!=10000 || src_overrun) $fatal(1,"nominal mailbox count/overrun");
        send_word(10000);
        // Deliberately violate busy: rejected word must not overwrite payload.
        @(negedge src_clk);src_valid=1;src_data=48'hbad_bad_bad_bad;
        @(negedge src_clk);src_valid=0;
        wait(!src_busy);repeat(4) @(negedge dst_clk);
        if(!src_overrun || checked!=10001) $fatal(1,"busy violation not detected");
        // Assert both ends together, as the real top does on KEY0/PLL unlock.
        @(negedge src_clk);src_rst_n=0;dst_rst_n=0;
        expected.delete();repeat(3) @(negedge src_clk);
        src_rst_n=1;repeat(2) @(negedge dst_clk);dst_rst_n=1;
        send_word(10002);wait(!src_busy);repeat(4) @(negedge dst_clk);
        if(src_overrun || expected.size()!=0 || accepted!=checked) $fatal(1,"reset recovery");
        $display("PASS tb_cdc_mailbox %0d atomic transfers, busy rejection, simultaneous reset with staggered release",checked);
        test_pass=1;
        $finish;
    end
    initial begin #10000000;$fatal(1,"mailbox timeout");end
endmodule
