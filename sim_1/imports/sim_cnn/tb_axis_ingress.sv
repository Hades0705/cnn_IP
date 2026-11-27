`timescale 1ns/1ps
// STIMULUS ONLY;NOT_RUN;no oracle or automated correctness verdict.
module tb_axis_ingress;

    import cnn_r4_synthetic_pkg::*;
    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,abort=0,start=0,busy=0;
    logic [1:0] mode=0;logic [31:0] expected=0,data=0;logic [3:0] strb=15;
    logic valid=0,last=0,ready,wv,wr=0,pb,pd,err,active;
    logic [63:0] word;logic [15:0] address;logic [1:0] wm,pm;
    logic [7:0] code;logic [23:0] received;int cycle_count=0;
    cnn_r4_axis_ingress dut(.clk(clk),.rst_n(rst_n),.abort_i(abort),.start_i(start),.inference_busy_i(busy),
        .mode_i(mode),.expected_bytes_i(expected),.tdata_i(data),.tstrb_i(strb),.tvalid_i(valid),.tlast_i(last),
        .tready_o(ready),.word_valid_o(wv),.word_ready_i(wr),.word_data_o(word),.word_address_o(address),.word_mode_o(wm),
        .packet_begin_o(pb),.packet_done_o(pd),.error_o(err),.active_o(active),.packet_mode_o(pm),.error_code_o(code),.accepted_beats_o(received));
    always @(negedge clk) begin cycle_count++;wr=(cycle_count%9>=4);end
    always @(posedge clk) if(rst_n) begin
        if(wv&&wr && (address<4 || address%8192==0 || $test$plusargs("VERBOSE")))
            $display("RX word mode=%0d index=%0d data=%h",wm,address,word);
        if(pb||pd||err) $display("RX begin=%b done=%b error=%b code=%h received=%0d active=%b",pb,pd,err,code,received,active);
    end
    task automatic recover;
        @(negedge clk);abort=1;valid=0;@(negedge clk);abort=0;repeat(3) @(negedge clk);
    endtask
    task automatic send(input logic [31:0] d,input bit tl,input logic [3:0] st=15);
        @(negedge clk);data=d;last=tl;strb=st;valid=1;
        do @(posedge clk);while(!ready);
        @(negedge clk);valid=0;last=0;
    endtask
    initial begin
        repeat(4) @(negedge clk);rst_n=1;
        if($test$plusargs("FULL")) for(int m=1;m<=3;m++) begin
            recover();mode=2'(m);expected=32'(beats(m)*4);
            for(int b=0;b<beats(m);b++) send(payload(m,b),b==beats(m)-1);
            repeat(10) @(negedge clk);
        end
        recover();mode=0;expected=0;send(0,1);
        recover();mode=1;expected=8;send(0,0);
        recover();mode=3;expected=131072;send(0,0,0);
        recover();mode=3;expected=131072;send(0,1); // odd half-word/early LAST
        recover();send(0,0,7);
        recover();send(0,0);send(0,0);send(0,1); // odd packet length
        recover();mode=2;expected=6656;send(0,0);send(32'h80000000,0); // illegal M
        recover();mode=2;expected=6656;send(0,0);send(1,0);send(64,0); // illegal shift_config upper bits
        recover();mode=2;expected=6656;send(0,0);send(1,0);send(0,0);send(1,0); // nonzero reserved
        recover();mode=2;expected=6656;
        for(int b=0;b<1664;b++) send(payload(2,b),0); // final accepted beat lacks LAST
        // Observe late LAST presented after fault;do not wait forever for READY.
        @(negedge clk);valid=1;last=1;data=0;repeat(12) @(negedge clk);
        $display("RX late-LAST observation ready=%b fault_code=%h",ready,code);valid=0;
        recover();mode=3;expected=131072;send(0,0);
        @(negedge clk);busy=1;valid=1;data=0;last=0;strb=15;
        repeat(10) @(negedge clk);$display("RX half-word busy stall ready=%b received=%0d",ready,received);
        busy=0;do @(posedge clk);while(!ready);@(negedge clk);valid=0;
        repeat(10) @(negedge clk);
        recover();mode=1;expected=300672;send(32'h11112222,0);
        mode=3;expected=131072;send(32'h33334444,0); // mode frozen across halves
        repeat(20) @(negedge clk);$display("RX stopped sender active=%b received=%0d",active,received);
        @(negedge clk);rst_n=0;repeat(3) @(negedge clk);rst_n=1;
        recover();mode=3;expected=131072;send(0,0); // reset a partial low-half
        @(negedge clk);rst_n=0;repeat(3) @(negedge clk);rst_n=1;
        repeat(5) @(negedge clk);$finish;
    end

    initial begin #1000000000; $display("WATCHDOG: observation window ended; inspect pending states/traffic"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_axis_ingress.vcd"); $dumpvars(0,tb_axis_ingress); end
endmodule
