// WM8731 control over I2C for simultaneous LINE-IN ADC and DAC, 48k/24-bit.
// Does not modify Lab1's original TX-only configuration module.
module wm8731_config_lab2 (
    input wire clk,
    input wire rst_n,
    output wire i2c_scl,
    inout wire i2c_sda,
    output reg config_done,
    output reg config_error
);
    localparam [6:0] ADDR = 7'h1A;
    localparam integer STARTUP_WAIT=100_000;
    reg [16:0] wait_count;
    reg [3:0] cfg_index;
    reg start;
    reg [6:0] reg_addr;
    reg [8:0] reg_data;
    wire busy, tx_done, tx_nack;

    always @(*) begin
        case (cfg_index)
          4'd0: begin reg_addr=7'h0F; reg_data=9'h000; end // RESET
          4'd1: begin reg_addr=7'h00; reg_data=9'h017; end // Left line-in 0 dB, unmuted
          4'd2: begin reg_addr=7'h01; reg_data=9'h017; end // Right line-in 0 dB, unmuted
          4'd3: begin reg_addr=7'h02; reg_data=9'h079; end // L headphone output
          4'd4: begin reg_addr=7'h03; reg_data=9'h079; end // R headphone output
          4'd5: begin reg_addr=7'h04; reg_data=9'h012; end // DACSEL=1, MUTEMIC=1, INSEL=line
          4'd6: begin reg_addr=7'h05; reg_data=9'h000; end // Digital path normal
          4'd7: begin reg_addr=7'h06; reg_data=9'h002; end // MICPD=1; LINEIN,ADC,DAC active
          4'd8: begin reg_addr=7'h07; reg_data=9'h00A; end // I2S 24-bit, codec slave
          4'd9: begin reg_addr=7'h08; reg_data=9'h000; end // 48k MCLK=256Fs
          default:begin reg_addr=7'h09; reg_data=9'h001; end // ACTIVE=1 last
        endcase
    end

    i2c_master_write #(.CLK_HZ(50_000_000),.I2C_HZ(100_000)) u_i2c (
        .clk(clk),.rst_n(rst_n),.start(start),.dev_addr(ADDR),
        .reg_addr(reg_addr),.reg_data(reg_data),
        .scl(i2c_scl),.sda(i2c_sda),.busy(busy),.done(tx_done),.nack(tx_nack)
    );
    always @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        start<=0; cfg_index<=0; wait_count<=0;
        config_done<=0; config_error<=0;
      end else begin
        start<=0;
        if (!config_done && !config_error) begin
          if (wait_count < STARTUP_WAIT-1) wait_count<=wait_count+1'b1;
          else if (!busy && !tx_done) start<=1;
          if (tx_done) begin
            if (tx_nack) config_error<=1;
            else if (cfg_index==4'd10) config_done<=1;
            else cfg_index<=cfg_index+1'b1;
          end
        end
      end
    end
endmodule
