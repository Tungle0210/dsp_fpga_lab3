// Independent RBJ real-number model. Only used by testbenches.
// No reads of DUT state, coefficient functions, or DUT output in this oracle.
real rb[0:2][0:8][0:4];
real mx1[0:2], mx2[0:2], my1[0:2], my2[0:2];
localparam real PI = 3.14159265358979323846;
function automatic real absr(input real v); return v < 0 ? -v : v; endfunction
function automatic int pcm_clip(input real v);
    if (v > 8388607.0) return 8388607;
    if (v < -8388608.0) return -8388608;
    return int'($floor(v + 0.5));
endfunction
task automatic reference_init;
    real a, c, s, beta, alpha, a0;
    for (int band=0; band<3; band++) begin
        c=$cos(2.0*PI*(band==0 ? 250.0 : band==1 ? 1000.0 : 4000.0)/48000.0);
        s=$sin(2.0*PI*(band==0 ? 250.0 : band==1 ? 1000.0 : 4000.0)/48000.0);
        for (int g=0; g<9; g++) begin
            a=10.0**((g-4)*3.0/40.0); beta=$sqrt(2.0*a)*s; alpha=s/(2.0*0.75);
            if (band==0) begin
                a0=(a+1)+(a-1)*c+beta;
                rb[band][g][0]=a*((a+1)-(a-1)*c+beta)/a0;
                rb[band][g][1]=2*a*((a-1)-(a+1)*c)/a0;
                rb[band][g][2]=a*((a+1)-(a-1)*c-beta)/a0;
                rb[band][g][3]=-2*((a-1)+(a+1)*c)/a0;
                rb[band][g][4]=((a+1)+(a-1)*c-beta)/a0;
            end else if (band==1) begin
                a0=1+alpha/a;
                rb[band][g][0]=(1+alpha*a)/a0;
                rb[band][g][1]=-2*c/a0;
                rb[band][g][2]=(1-alpha*a)/a0;
                rb[band][g][3]=-2*c/a0;
                rb[band][g][4]=(1-alpha/a)/a0;
            end else begin
                a0=(a+1)-(a-1)*c+beta;
                rb[band][g][0]=a*((a+1)+(a-1)*c+beta)/a0;
                rb[band][g][1]=-2*a*((a-1)+(a+1)*c)/a0;
                rb[band][g][2]=a*((a+1)+(a-1)*c-beta)/a0;
                rb[band][g][3]=2*((a-1)-(a+1)*c)/a0;
                rb[band][g][4]=((a+1)-(a-1)*c-beta)/a0;
            end
        end
    end
endtask
task automatic reference_reset;
    for(int b=0;b<3;b++) begin mx1[b]=0;mx2[b]=0;my1[b]=0;my2[b]=0;end
endtask
task automatic reference_step(input int x, gb, gm, gt, output int result);
    int g, stage_pcm;
    real y;
    stage_pcm=x;
    for(int b=0;b<3;b++) begin
        g=b==0 ? gb : b==1 ? gm : gt;
        if(g>8) g=4;
        y=rb[b][g][0]*stage_pcm+rb[b][g][1]*mx1[b]+rb[b][g][2]*mx2[b]
            -rb[b][g][3]*my1[b]-rb[b][g][4]*my2[b];
        mx2[b]=mx1[b];mx1[b]=stage_pcm;my2[b]=my1[b];
        if(y>67108863.96875) y=67108863.96875;
        if(y< -67108864.0) y= -67108864.0;
        my1[b]=y;stage_pcm=pcm_clip(y);
    end
    result=stage_pcm;
endtask
function automatic real response_db(input int gb,gm,gt,hz);
    real w,nr,ni,dr,di,total;
    int g;
    w=2.0*PI*hz/48000.0; total=0;
    for(int b=0;b<3;b++) begin
        g=b==0 ? gb : b==1 ? gm : gt;
        nr=rb[b][g][0]+rb[b][g][1]*$cos(w)+rb[b][g][2]*$cos(2*w);
        ni=-rb[b][g][1]*$sin(w)-rb[b][g][2]*$sin(2*w);
        dr=1+rb[b][g][3]*$cos(w)+rb[b][g][4]*$cos(2*w);
        di=-rb[b][g][3]*$sin(w)-rb[b][g][4]*$sin(2*w);
        total+=10.0*$ln((nr*nr+ni*ni)/(dr*dr+di*di))/$ln(10.0);
    end
    return total;
endfunction
