`timescale 1ns/1ps
module cnn_r4_native_fixture;
    import cnn_r4_synthetic_pkg::*;
    logic clk=0;always #5 clk=~clk;
    logic rst_n=0;logic [5:0] awaddr=0,araddr=0;
    logic awvalid=0,awready,wvalid=0,wready,bvalid,bready=1;
    logic [31:0] wdata=0,rdata;logic [3:0] wstrb=0;logic [1:0] bresp,rresp;
    logic arvalid=0,arready,rvalid,rready=1;
    logic [31:0] si_data=0;logic [3:0] si_strb=15;logic si_valid=0,si_last=0,si_ready;
    wire [31:0] mo_data;wire [3:0] mo_strb;wire mo_valid,mo_last;logic mo_ready=0;
    integer raw_beats=0,cycles=0,raw_file=0;bit final_seen=0;
    cnn dut(.s00_axi_aclk(clk),.s00_axi_aresetn(rst_n),.s00_axi_awaddr(awaddr),.s00_axi_awprot(3'b0),
        .s00_axi_awvalid(awvalid),.s00_axi_awready(awready),.s00_axi_wdata(wdata),.s00_axi_wstrb(wstrb),
        .s00_axi_wvalid(wvalid),.s00_axi_wready(wready),.s00_axi_bresp(bresp),.s00_axi_bvalid(bvalid),.s00_axi_bready(bready),
        .s00_axi_araddr(araddr),.s00_axi_arprot(3'b0),.s00_axi_arvalid(arvalid),.s00_axi_arready(arready),
        .s00_axi_rdata(rdata),.s00_axi_rresp(rresp),.s00_axi_rvalid(rvalid),.s00_axi_rready(rready),
        .s00_axis_aclk(clk),.s00_axis_aresetn(rst_n),.s00_axis_tdata(si_data),.s00_axis_tstrb(si_strb),
        .s00_axis_tvalid(si_valid),.s00_axis_tlast(si_last),.s00_axis_tready(si_ready),
        .m00_axis_aclk(clk),.m00_axis_aresetn(rst_n),.m00_axis_tdata(mo_data),.m00_axis_tstrb(mo_strb),
        .m00_axis_tvalid(mo_valid),.m00_axis_tlast(mo_last),.m00_axis_tready(mo_ready));
    task automatic reset_all;
        rst_n=0;repeat(4) @(negedge clk);rst_n=1;repeat(4) @(negedge clk);
    endtask
    task automatic write_axi(input logic [5:0] address,input logic [31:0] data,input logic [3:0] enables=15);
        // AW-first,one request at a time is a characterization stimulus choice,
        // not a repair or claim of general compliance of the native template.
        @(negedge clk);awaddr=address;awvalid=1;
        do @(posedge clk);while(!awready);
        @(negedge clk);awvalid=0;repeat(3) @(negedge clk);
        wdata=data;wstrb=enables;wvalid=1;
        do @(posedge clk);while(!wready);
        @(negedge clk);wvalid=0;
        repeat(5) @(negedge clk);
        $display("NATIVE write observation address=%h data=%h",address,data);
    endtask
    task automatic read_axi(input logic [5:0] address);
        @(negedge clk);araddr=address;arvalid=1;rready=0;
        do @(posedge clk);while(!arready);
        @(negedge clk);arvalid=0;
        repeat(5) begin @(negedge clk);$display("NATIVE R stall valid=%b data=%h",rvalid,rdata);end
        rready=1;repeat(3) @(negedge clk);
    endtask
    task automatic packet(input integer mode);
        write_axi(4,32'(mode));write_axi(8,32'(beats(mode)*4));
        for(int b=0;b<beats(mode);b++) begin
            @(negedge clk);si_data=payload(mode,b);si_strb=15;si_last=(b==beats(mode)-1);si_valid=1;
            do @(posedge clk);while(!si_ready);
            @(negedge clk);si_valid=0;si_last=0;
            if(b%8192==0) $display("NATIVE input mode=%0d accepted index=%0d",mode,b);
        end
        repeat(6) @(negedge clk);
    endtask
    always @(negedge clk) begin cycles++;mo_ready=(cycles%17>=7);end
    always @(posedge clk) if(rst_n && mo_valid && mo_ready) begin
        $display("NATIVE raw output beat=%0d data=%h strb=%h last=%b",raw_beats,mo_data,mo_strb,mo_last);
        if(raw_file) $fdisplay(raw_file,"%0d %08h %b",raw_beats,mo_data,mo_last);
        raw_beats++;if(mo_last) final_seen=1;
    end
    initial if($test$plusargs("COLLECT")) raw_file=$fopen("cnn_raw_transfers.txt","w");
    final if(raw_file) $fclose(raw_file);
endmodule
