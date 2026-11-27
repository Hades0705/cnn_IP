`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_weight_bram;

    logic clk=0;
    always #5 clk=~clk;
    logic we=0,re=0;
    logic [3:0] bank=0;
    logic [11:0] wa=0,ra=0;
    logic [63:0] wd=0;
    wire [1023:0] rd;
    int boundaries[0:11]='{0,8,9,44,45,188,189,764,765,1916,1917,2348};
    cnn_r3_weight_bram_banked dut(
        .clk(clk),
        .write_i(we),
        .write_bank_i(bank),
        .write_address_i(wa),
        .write_data_i(wd),
        .read_i(re),
        .read_address_i(ra),
        .read_data_o(rd)
    );
    initial begin
        $display("Inspect bank0..15,layer group boundaries,synchronous reads and illegal address2349");
        for(int g=0;g<12;g++) begin
            for(int b=0;b<16;b++) begin
                @(negedge clk);we=1;bank=4'(b);wa=12'(boundaries[g]);
                wd=64'had00000000000000 | (64'(boundaries[g])<<8) | 64'(b);
            end
        end

        @(negedge clk);we=0;

        for(int g=0;g<12;g++) begin
            re=1;ra=12'(boundaries[g]);
            @(negedge clk);
            $display("weight group=%0d banks=%h",ra,rd);
        end

        ra=2349;
        @(negedge clk);
        $display("weight out-of-range group=%0d data=%h",ra,rd);
        re=0;
        repeat(3) @(negedge clk);$finish;
    end

    initial begin
        #200000;
        $display("WATCHDOG: observation window ended; inspect signals/traffic manually");
        $finish;
    end
    initial begin
        if($test$plusargs("WAVES")) begin
            $dumpfile("tb_weight_bram.vcd");
            $dumpvars(0,tb_weight_bram);
        end
    end
endmodule
