// Asynchronous assert, synchronous release in the target clock domain.
module reset_sync (
    input wire clk, input wire async_rst_n, output wire rst_n
);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION \"FORCED IF ASYNCHRONOUS\"" *) reg [1:0] ff;
    always @(posedge clk or negedge async_rst_n) begin
        if (!async_rst_n) ff <= 2'b00;
        else ff <= {ff[0],1'b1};
    end
    assign rst_n=ff[1];
endmodule
