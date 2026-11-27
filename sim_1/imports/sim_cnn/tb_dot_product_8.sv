`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_dot_product_8;

    logic clk=0;
    always #5 clk=~clk;
    logic rst_n=0,valid_i=0,valid_o;
    logic [3:0] tag_i=0,tag_o;
    logic [63:0] activations=0,weights=0;
    logic signed [18:0] dot;

    cnn_r3_dot_product_8 dut(
        .clk(clk),
        .rst_n(rst_n),
        .valid_i(valid_i),
        .position_i(tag_i),
        .activations_i(activations),
        .weights_i(weights),
        .valid_o(valid_o),
        .position_o(tag_o),
        .dot_o(dot)
    );

    always @(posedge clk) begin
        #1;
        if(valid_o) begin
            $display("dot time=%0t tag=%0d signed_dot=%0d",$time,tag_o,dot);
        end
    end
    initial begin
        $display("Inspect signed19-bit reduction,tag latency and valid gaps; DUT=cnn_r3_dot_product_8");
        repeat(3) @(negedge clk);
        rst_n=1;
        for(int i=0;i<40;i++) begin
            @(negedge clk);
            valid_i=(i%7!=6);
            tag_i=4'(i);
            for(int n=0;n<8;n++) begin
                activations[n*8+:8]=(i<4)?8'h80:((i<8)?8'h7f:8'(i*17+n*31));
                weights[n*8+:8]=(i<4)?8'h80:((i<8)?8'h7f:8'(i*11-n*13));
            end
            if(i==39) begin
                activations=0;
                weights=0;
            end
        end
        @(negedge clk);valid_i=0;
        repeat(4) @(negedge clk);
        $display("Directed dot stimulus complete; user determines correctness");
        $finish;
    end

    initial begin
        #200000;
        $display("WATCHDOG: observation window ended; inspect signals/traffic manually");
        $finish;
    end
    initial 
        if($test$plusargs("WAVES")) begin
            $dumpfile("tb_dot_product_8.vcd");
            $dumpvars(0,tb_dot_product_8);
        end
endmodule
