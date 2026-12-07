// ============================================================================
// biquad_df1.sv - Biquad Direct Form I, 1 bo nhan dung chung, chay tuan tu
// ----------------------------------------------------------------------------
//  y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]
//  x_in, y_out : signed Q4.28 (32 bit)
//  b0..a2      : signed Q5.27 (32 bit)
//  Tich Q4.28 x Q5.27 = Q9.55 (64 bit), accumulator 72 bit (khong tran).
//  Ve Q4.28: cong 2^26 (lam tron) roi >>> 27, saturate ve 32 bit.
//  Giao thuc : in_valid (1 xung) -> out_valid (1 xung), latency co dinh 7 clk.
//  Dang xu ly (busy) thi in_valid bi bo qua (48 kHz @ 50 MHz => ~1041 clk/mau).
//  Error feedback (fraction saving): phan du khi lam tron Q9.55->Q4.28 duoc cong
//  lai vao mau ke tiep => nhieu lam tron bi dinh hinh (1 - z^-1), trien tieu o DC.
//  Can thiet vi cuc cua low-shelf 250 Hz o 48 kHz nam sat z=1 (khuech dai nhieu
//  lam tron ~ 1/(1+a1+a2) ~ 1600 lan); neu khong co, dau ra ket o +-10 LSB (limit cycle).
//  5 he so duoc chot (latch) tai chu ky in_valid => doi gain_sel khong lam
//  lech he so trong mot phep tinh.
// ============================================================================
module biquad_df1 (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               in_valid,
    input  logic signed [31:0] x_in,
    input  logic signed [31:0] b0, b1, b2, a1, a2,
    output logic               out_valid,
    output logic signed [31:0] y_out
);
    typedef enum logic [1:0] {S_IDLE, S_MAC, S_OUT} state_t;
    state_t st;

    logic [2:0]         idx;
    logic signed [31:0] x0, x1, x2, y1, y2;
    logic signed [31:0] cb0, cb1, cb2, ca1, ca2;
    logic signed [71:0] acc;
    logic signed [27:0] rem;          // phan du lam tron (error feedback), |rem| <= 2^26

    // ---- chon toan hang cho bo nhan duy nhat ----
    logic signed [31:0] op_a, op_b;
    always_comb begin
        case (idx)
            3'd0:    begin op_a = x0; op_b = cb0; end
            3'd1:    begin op_a = x1; op_b = cb1; end
            3'd2:    begin op_a = x2; op_b = cb2; end
            3'd3:    begin op_a = y1; op_b = ca1; end
            default: begin op_a = y2; op_b = ca2; end
        endcase
    end
    logic signed [63:0] prod;
    assign prod = op_a * op_b;

    // ---- lam tron + saturate Q9.55 -> Q4.28 ----
    logic signed [71:0] acc_rnd;
    logic signed [31:0] y_sat;
    logic               sat_flag;
    logic signed [71:0] rem_full;
    always_comb begin
        sat_flag = 1'b0;
        acc_rnd = (acc + 72'sd67108864) >>> 27;          // + 2^26, >>> 27
        if (acc_rnd > 72'sd2147483647) begin
            y_sat = 32'sh7FFFFFFF; sat_flag = 1'b1;
        end else if (acc_rnd < -72'sd2147483648) begin
            y_sat = 32'sh80000000; sat_flag = 1'b1;
        end else
            y_sat = acc_rnd[31:0];
        rem_full = acc - (({{40{y_sat[31]}}, y_sat}) <<< 27);   // phan du that
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; idx <= 3'd0; out_valid <= 1'b0;
            x0 <= '0; x1 <= '0; x2 <= '0; y1 <= '0; y2 <= '0;
            cb0 <= '0; cb1 <= '0; cb2 <= '0; ca1 <= '0; ca2 <= '0;
            acc <= '0; y_out <= '0; rem <= '0;
        end else begin
            out_valid <= 1'b0;
            case (st)
                S_IDLE: if (in_valid) begin
                    x0  <= x_in;
                    cb0 <= b0; cb1 <= b1; cb2 <= b2; ca1 <= a1; ca2 <= a2;
                    acc <= {{44{rem[27]}}, rem};   // nap phan du cua mau truoc
                    idx <= 3'd0; st <= S_MAC;
                end
                S_MAC: begin
                    acc <= (idx >= 3'd3) ? (acc - prod) : (acc + prod);
                    idx <= idx + 3'd1;
                    if (idx == 3'd4) st <= S_OUT;
                end
                S_OUT: begin
                    y_out <= y_sat;
                    rem   <= sat_flag ? 28'sd0 : rem_full[27:0];   // xoa khi bao hoa (chong windup)
                    y1 <= y_sat;  y2 <= y1;
                    x1 <= x0;     x2 <= x1;
                    out_valid <= 1'b1;
                    st <= S_IDLE;
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
