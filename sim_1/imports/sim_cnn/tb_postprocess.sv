`timescale 1ns/1ps
// STIMULUS ONLY;NOT_RUN;no oracle or automated correctness verdict.
module tb_postprocess;

    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,vi=0,vo;logic signed [31:0] acc=0,bias=0,biased;
    logic [31:0] m=1;logic [5:0] shift=0;logic signed [7:0] value;
    cnn_r4_postproc dut(.clk(clk),.rst_n(rst_n),.valid_i(vi),.accumulator_i(acc),.bias_i(bias),
        .multiplier_i(m),.shift_i(shift),.valid_o(vo),.biased_o(biased),.value_o(value));
    always @(posedge clk) begin
        if(vi) $display("post input time=%0t acc=%0d bias=%0d M=%0d shift=%0d",$time,acc,bias,m,shift);
        #1;if(vo) $display("post output time=%0t biased=%0d value=%0d",$time,biased,value);
    end
    initial begin
        $display("Observe two-stage valid alignment,bias wrap,negative ties before ReLU,shift0/63 and saturation");
        repeat(3) @(negedge clk);rst_n=1;
        for(int i=0;i<24;i++) begin
            @(negedge clk);vi=1;bias=0;m=1;shift=1;
            case(i)
                0:acc=1;1:acc=-1;2:acc=3;3:acc=-3;
                4:begin acc=127;shift=0;end 5:begin acc=128;shift=0;end
                6:begin acc=-128;shift=0;end 7:begin acc=-129;shift=0;end
                8:begin acc=32'sh7fffffff;bias=1;shift=0;end
                9:begin acc=32'sh80000000;bias=-1;shift=0;end
                10:begin acc=32'sh7fffffff;m=32'h7fffffff;shift=63;end
                11:begin acc=32'sh80000000;m=32'h7fffffff;shift=63;end
                12:begin acc=-333;bias=-19;m=0;shift=0;end
                default:begin acc=32'(i*73-1000);bias=-17;m=777;shift=6'(i%16);end
            endcase
        end
        @(negedge clk);vi=0;repeat(5) @(negedge clk);
        rst_n=0;@(negedge clk);rst_n=1;repeat(4) @(negedge clk);$finish;
    end

    initial begin #100000; $display("WATCHDOG: observation window ended; inspect pending states/traffic"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_postprocess.vcd"); $dumpvars(0,tb_postprocess); end
endmodule
