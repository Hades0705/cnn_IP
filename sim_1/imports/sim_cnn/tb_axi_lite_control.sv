`timescale 1ns/1ps
// STIMULUS/OBSERVATION ONLY. Agent execution: NOT_RUN. No correctness verdict.
module tb_axi_lite_control;

    // Observes the native S00_AXI with the application telemetry inputs connected.
    logic clk=0;always #5 clk=~clk;
    logic rst_n=0;logic [5:0] awaddr=0,araddr=0;
    logic awvalid=0,awready,wvalid=0,wready,bvalid,bready=1;
    logic [31:0] wdata=0,rdata;logic [3:0] strb=15;logic [1:0] bresp,rresp;
    logic arvalid=0,arready,rvalid,rready=1;
    logic [31:0] application_live_counter=0;
    always @(posedge clk) if(!rst_n) application_live_counter<=0;else application_live_counter<=application_live_counter+1;
    cnn_slave_lite_v1_0_S00_AXI dut(
        .app_status_i(application_live_counter),.app_diagnostic_i(32'h12345678),
        .app_perf_cycles_i({application_live_counter,application_live_counter}),.app_input_present_i(1'b0),
.S_AXI_ACLK(clk),.S_AXI_ARESETN(rst_n),
        .S_AXI_AWADDR(awaddr),.S_AXI_AWPROT(3'b0),.S_AXI_AWVALID(awvalid),.S_AXI_AWREADY(awready),
        .S_AXI_WDATA(wdata),.S_AXI_WSTRB(strb),.S_AXI_WVALID(wvalid),.S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp),.S_AXI_BVALID(bvalid),.S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr),.S_AXI_ARPROT(3'b0),.S_AXI_ARVALID(arvalid),.S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata),.S_AXI_RRESP(rresp),.S_AXI_RVALID(rvalid),.S_AXI_RREADY(rready));
    always @(posedge clk) if(rst_n) begin
        if(awvalid&&awready) $display("AW accepted address=%h",awaddr);
        if(wvalid&&wready) $display("W accepted data=%h strobes=%h",wdata,strb);
        if(bvalid&&bready) $display("B accepted response=%b",bresp);
        if(rvalid) $display("R visible ready=%b data=%h response=%b",rready,rdata,rresp);
    end
    task automatic reset_shell;
        @(negedge clk);rst_n=0;awvalid=0;wvalid=0;arvalid=0;bready=1;rready=1;
        repeat(3) @(negedge clk);rst_n=1;repeat(3) @(negedge clk);
    endtask
    task automatic aw_first(input logic [5:0] address,input logic [31:0] data,input logic [3:0] enables);
        @(negedge clk);awaddr=address;awvalid=1;
        do @(posedge clk);while(!awready);
        @(negedge clk);awvalid=0;repeat(3) @(negedge clk);
        wdata=data;strb=enables;wvalid=1;
        do @(posedge clk);while(!wready);
        @(negedge clk);wvalid=0;repeat(4) @(negedge clk);
    endtask
    task automatic read_word(input logic [5:0] address);
        @(negedge clk);araddr=address;arvalid=1;
        do @(posedge clk);while(!arready);
        @(negedge clk);arvalid=0;repeat(4) @(negedge clk);
    endtask
    initial begin
        $display("Inspect native16-write/four-read scratch behavior,AW/W skew and R stall; no CNN commands yet");
        reset_shell();
        for(int i=0;i<16;i++) aw_first(6'(i*4),32'habc00000+32'(i),15);
        for(int i=0;i<4;i++) read_word(6'(i*4));
        aw_first(0,32'h12345678,4'b0101);read_word(0);
        // Live scratch read while another write changes the same stored word.
        @(negedge clk);rready=0;araddr=0;arvalid=1;
        do @(posedge clk);while(!arready);
        @(negedge clk);arvalid=0;
        aw_first(0,32'hfeedabcd,15);repeat(4) @(negedge clk);
        $display("R-stall observation window ended; inspect whether data changed during pending R");
        rready=1;repeat(4) @(negedge clk);
        // Simultaneous AW/W followed by an intentionally stalled B response.
        reset_shell();@(negedge clk);awaddr=4;awvalid=1;wdata=32'h55667788;strb=15;wvalid=1;bready=0;
        @(negedge clk);awvalid=0;wvalid=0;repeat(8) @(negedge clk);
        $display("B-stall observation bvalid=%b awready=%b wready=%b",bvalid,awready,wready);
        bready=1;repeat(5) @(negedge clk);
        // W-before-AW observation: bounded wait,then reset instead of assuming a B response.
        reset_shell();
        fork
            begin
                @(negedge clk);wdata=32'h10203040;strb=15;wvalid=1;
                do @(posedge clk);while(!wready);
                @(negedge clk);wvalid=0;
            end
            begin
                repeat(5) @(negedge clk);awaddr=8;awvalid=1;
                do @(posedge clk);while(!awready);
                @(negedge clk);awvalid=0;
            end
        join
        repeat(12) @(negedge clk);
        $display("W-before-AW bounded observation: bvalid=%b; inspect writes and response timing",bvalid);
        for(int i=0;i<4;i++) read_word(6'(i*4));
        reset_shell();$display("Characterization stimulus complete; no protocol verdict assigned");$finish;
    end

    initial begin #500000; $display("WATCHDOG: observation window ended; inspect signals/traffic manually"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_axi_lite_control.vcd"); $dumpvars(0,tb_axi_lite_control); end
endmodule
