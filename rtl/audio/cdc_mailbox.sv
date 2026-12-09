// Coherent multi-bit toggle/ack mailbox. One outstanding transfer.
// Both ends may be clocked asynchronously. Source payload remains immutable
// from req toggle until synchronized ack. Sink samples only after req sync.
module cdc_mailbox #(
    parameter integer WIDTH = 48
)(
    input  wire             src_clk,
    input  wire             src_rst_n,
    input  wire             src_valid,
    input  wire [WIDTH-1:0] src_data,
    output wire             src_busy,
    output reg              src_overrun,
    input  wire             dst_clk,
    input  wire             dst_rst_n,
    output reg              dst_valid,
    output reg [WIDTH-1:0]  dst_data
);
    reg [WIDTH-1:0] hold_src;
    reg req_toggle;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION \"FORCED IF ASYNCHRONOUS\"" *) reg ack_meta;
    reg ack_sync;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION \"FORCED IF ASYNCHRONOUS\"" *) reg req_meta;
    reg req_sync;
    reg req_seen;
    reg ack_toggle;

    assign src_busy = (req_toggle != ack_sync);

    always @(posedge src_clk or negedge src_rst_n) begin
        if (!src_rst_n) begin
            hold_src <= {WIDTH{1'b0}};
            req_toggle <= 1'b0;
            ack_meta <= 1'b0;
            ack_sync <= 1'b0;
            src_overrun <= 1'b0;
        end else begin
            ack_meta <= ack_toggle;
            ack_sync <= ack_meta;
            if (src_valid) begin
                if (src_busy) src_overrun <= 1'b1;
                else begin
                    hold_src <= src_data;
                    req_toggle <= ~req_toggle;
                end
            end
        end
    end

    always @(posedge dst_clk or negedge dst_rst_n) begin
        if (!dst_rst_n) begin
            req_meta <= 1'b0;
            req_sync <= 1'b0;
            req_seen <= 1'b0;
            ack_toggle <= 1'b0;
            dst_data <= {WIDTH{1'b0}};
            dst_valid <= 1'b0;
        end else begin
            req_meta <= req_toggle;
            req_sync <= req_meta;
            dst_valid <= 1'b0;
            if (req_sync != req_seen) begin
                dst_data <= hold_src;
                dst_valid <= 1'b1;
                req_seen <= req_sync;
                ack_toggle <= req_sync;
            end
        end
    end
endmodule
