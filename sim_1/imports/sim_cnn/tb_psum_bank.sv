`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_psum_bank;

    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,clear=0,ready,cleared,valid=0;
    logic [3:0] pos=0,rpos=0;logic [303:0] dots=0;wire [511:0] sums;
    cnn_r3_psum_bank dut(.clk(clk),.rst_n(rst_n),.clear_i(clear),.clear_ready_o(ready),
        .clear_done_o(cleared),.update_valid_i(valid),.update_position_i(pos),.dots_i(dots),
        .read_position_i(rpos),.sums_o(sums));
    task automatic show_position(input int p);
        rpos=4'(p);#1;$write("psum pos=%0d lanes:",p);
        for(int lane=0;lane<16;lane++) $write(" %0d",$signed(sums[lane*32+:32]));
        $write("\n");
    endtask
    initial begin
        $display("Inspect repeated-position RAW,tag sequence,clear accepted only without update");
        repeat(3) @(negedge clk);rst_n=1;
        for(int i=0;i<40;i++) begin
            @(negedge clk);valid=1;pos=(i<16)?4'd3:4'(i%16);
            for(int lane=0;lane<16;lane++) dots[lane*19+:19]=19'((lane-8)*(i+1));
        end
        @(negedge clk);valid=0;repeat(2) @(negedge clk);
        for(int p=0;p<16;p++) show_position(p);
        @(negedge clk);clear=1;@(negedge clk);clear=0;
        $display("clear_done=%b clear_ready=%b",cleared,ready);show_position(3);
        @(negedge clk);valid=1;pos=3;
        @(negedge clk);rst_n=0;valid=0;@(negedge clk);rst_n=1;
        show_position(3);$finish;
    end

    initial begin #200000; $display("WATCHDOG: observation window ended; inspect signals/traffic manually"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_psum_bank.vcd"); $dumpvars(0,tb_psum_bank); end
endmodule
