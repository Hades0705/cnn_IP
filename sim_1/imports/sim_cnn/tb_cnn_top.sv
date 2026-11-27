`timescale 1ns/1ps
// STIMULUS ONLY;NOT_RUN;no oracle or automated correctness verdict.
module tb_cnn_top;

    cnn_r4_native_fixture f();
    initial begin
        $display("Native top observation;FULL requires approved application patch/source registration. AXI protocol blocker remains.");
        f.reset_all();
        if($test$plusargs("FULL")) begin
            for(int m=1;m<=3;m++) f.packet(m);
            for(int a=0;a<4;a++) f.read_axi(6'(a*4));
            f.write_axi(0,1,1);wait(f.final_seen);repeat(8) @(negedge f.clk);
            f.write_axi(12,1,1);for(int a=0;a<4;a++) f.read_axi(6'(a*4));
        end else begin
            for(int a=0;a<4;a++) begin f.write_axi(6'(a*4),32'h10101010+32'(a));f.read_axi(6'(a*4));end
            repeat(200) @(negedge f.clk);
        end
        $display("Native observation ended;raw transfer count=%0d",f.raw_beats);$finish;
    end

    initial begin #1000000000; $display("WATCHDOG: observation window ended; inspect pending states/traffic"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_cnn_top.vcd"); $dumpvars(0,tb_cnn_top); end
endmodule
