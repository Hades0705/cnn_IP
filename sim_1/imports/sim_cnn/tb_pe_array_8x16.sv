`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_pe_array_8x16;

    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,vi=0,vo;logic [3:0] pi=0,po;
    logic [63:0] a=0;logic [1023:0] w=0;wire [303:0] d;
    cnn_r3_pe_array_8x16 dut(.clk(clk),.rst_n(rst_n),.valid_i(vi),.position_i(pi),
        .activations_i(a),.weights_i(w),.valid_o(vo),.position_o(po),.dots_o(d));
    always @(posedge clk) begin
        #1;if(vo) begin
            $write("PE time=%0t pos=%0d lanes:",$time,po);
            for(int lane=0;lane<16;lane++) $write(" %0d",$signed(d[lane*19+:19]));
            $write("\n");
        end
    end
    initial begin
        $display("Inspect all16 lanes,byte order,independent weights and tag alignment");
        repeat(3) @(negedge clk);rst_n=1;
        for(int cycle=0;cycle<48;cycle++) begin
            @(negedge clk);vi=(cycle%11!=10);pi=4'(cycle%16);
            for(int n=0;n<8;n++) a[n*8+:8]=8'(cycle+n-24);
            for(int lane=0;lane<16;lane++) for(int n=0;n<8;n++)
                w[(lane*8+n)*8+:8]=8'(lane*7+n*3-cycle);
        end
        @(negedge clk);vi=0;repeat(4) @(negedge clk);$finish;
    end

    initial begin #200000; $display("WATCHDOG: observation window ended; inspect signals/traffic manually"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_pe_array_8x16.vcd"); $dumpvars(0,tb_pe_array_8x16); end
endmodule
