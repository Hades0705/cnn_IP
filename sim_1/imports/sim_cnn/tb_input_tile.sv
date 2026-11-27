`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_input_tile;

    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,request=0,ready,complete,re,rgb=1;
    logic [7:0] width=128,y=0,x=0;logic [4:0] groups=1,cg=0;
    logic [13:0] address;logic [63:0] data=0,activation;
    logic [3:0] pos=0;logic [1:0] kh=0,kw=0;
    cnn_r3_input_tile dut(.clk(clk),.rst_n(rst_n),.request_i(request),.request_ready_o(ready),
        .complete_o(complete),.width_i(width),.tile_y_i(y),.tile_x_i(x),
        .channel_groups_i(groups),.channel_group_i(cg),.rgb_i(rgb),
        .memory_read_o(re),.memory_address_o(address),.memory_data_i(data),
        .position_i(pos),.kh_i(kh),.kw_i(kw),.activation_o(activation));
    always @(posedge clk) if(re) begin
        data<=64'hfedcba9800000000 | 64'(address);
        $display("halo memory request address=%0d",address);
    end
    task automatic fill(input int w,yy,xx,input bit first_rgb);
        @(negedge clk);width=8'(w);y=8'(yy);x=8'(xx);rgb=first_rgb;
        groups=first_rgb?1:16;cg=first_rgb?0:15;request=1;
        @(negedge clk);request=0;wait(complete);@(negedge clk);
        $display("halo complete width=%0d y=%0d x=%0d rgb=%b",w,yy,xx,first_rgb);
        for(int p=0;p<16;p++) for(int h=0;h<3;h++) for(int k=0;k<3;k++) begin
            pos=4'(p);kh=2'(h);kw=2'(k);#1;
            $display("halo pos=%0d kh=%0d kw=%0d activation=%h",p,h,k,activation);
        end
    endtask
    initial begin
        $display("Inspect320-byte halo,padding,RGB lane mask and width4 partial positions");
        repeat(3) @(negedge clk);rst_n=1;
        fill(128,0,0,1);fill(128,126,120,1);fill(4,2,0,0);
        $finish;
    end

    initial begin #200000; $display("WATCHDOG: observation window ended; inspect signals/traffic manually"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_input_tile.vcd"); $dumpvars(0,tb_input_tile); end
endmodule
