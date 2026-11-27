`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_fmap_pingpong;

    logic clk=0;always #5 clk=~clk;
    logic we=0,wb=0,re=0,rb=0;logic [13:0] wa=0,ra=0;
    logic [63:0] wd=0;wire [63:0] rd;
    int addresses[0:3]='{0,1,8191,16383};
    cnn_r3_fmap_pingpong dut(.clk(clk),.write_i(we),.write_bank_i(wb),.write_address_i(wa),
        .write_data_i(wd),.read_i(re),.read_bank_i(rb),.read_address_i(ra),.read_data_o(rd));
    initial begin
        $display("Inspect both banks,boundaries,read enable hold and explicit external ownership swap");
        for(int b=0;b<2;b++) for(int a=0;a<4;a++) begin
            @(negedge clk);we=1;wb=1'(b);wa=14'(addresses[a]);wd=(64'(b)<<48)|64'(addresses[a]);
        end
        @(negedge clk);we=0;
        for(int b=0;b<2;b++) for(int a=0;a<4;a++) begin
            re=1;rb=1'(b);ra=14'(addresses[a]);@(negedge clk);
            $display("fmap read bank=%0d address=%0d data=%h",rb,ra,rd);
        end
        // Read bank0 while updating an already-initialized bank1 address.
        re=1;rb=0;ra=0;we=1;wb=1;wa=0;wd=64'h5566778899aabbcc;
        @(negedge clk);we=0;rb=1;@(negedge clk);
        $display("after owner swap: bank=%0d data=%h",rb,rd);
        re=0;repeat(3) @(negedge clk);$display("read disabled data=%h",rd);$finish;
    end

    initial begin #200000; $display("WATCHDOG: observation window ended; inspect signals/traffic manually"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_fmap_pingpong.vcd"); $dumpvars(0,tb_fmap_pingpong); end
endmodule
