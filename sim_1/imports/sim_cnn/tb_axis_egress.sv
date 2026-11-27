`timescale 1ns/1ps
// Legacy stimulus and opt-in P2 self-checks.
module tb_axis_egress;

    logic clk=0;always #5 clk=~clk;
    logic rst_n=0,abort=0,start=0,active,done,valid,last,ready=0;
    logic [5:0] index;logic [63:0] score;logic [31:0] data;logic [3:0] strb;
    integer beats=0,cycle_count=0;bit final_stall_done=0;
    bit p2_tx_mode;
    int p2_expect, p2_accepted;
    logic [63:0] p2_patterns[0:47];
    assign score=p2_tx_mode ? p2_patterns[index] : 64'h1234567800000000+64'(index)*64'h102030405;
    cnn_r4_axis_egress dut(.clk(clk),.rst_n(rst_n),.abort_i(abort),.start_i(start),
        .score_index_o(index),.score_i(score),.active_o(active),.done_o(done),
        .tdata_o(data),.tstrb_o(strb),.tvalid_o(valid),.tlast_o(last),.tready_i(ready));
    always @(posedge clk) if(valid&&ready&&!p2_tx_mode) begin
        $display("TX raw beat=%0d class=%0d data=%h strb=%h last=%b",beats,index,data,strb,last);beats++;
    end


    task automatic p2_check_beat(input int beat, input bit is_ready);
        logic [31:0] expected_data;
        expected_data=beat%2 ? p2_patterns[beat/2][63:32] : p2_patterns[beat/2][31:0];
        if (valid!==1'b1 || ready!==is_ready || done!==1'b0 || active!==1'b1 ||
            index!==6'(beat/2) || dut.high_half!==1'(beat%2) || last!==(beat==95) ||
            strb!==4'hf || data!==expected_data)
            $fatal(1,"P2 V4 beat=%0d ready=%b expected=%h got=%h last=%b",beat,is_ready,expected_data,data,last);
    endtask

    task automatic p2_start_packet;
        @(negedge clk); ready=0; start=1;
        @(negedge clk); start=0;
    endtask

    task automatic p2_drain(input int beats_to_send);
        int stalls;
        for(int b=0; b<beats_to_send; b++) begin
            stalls = (b==0 || b==1 || b==48 || b==95) ? 4 : 0;
            repeat(stalls) begin
                @(posedge clk); p2_check_beat(b,0);
                @(negedge clk);
            end
            ready=1;
            @(posedge clk);
            p2_check_beat(b,1);
            p2_accepted++;
            #1;
            if (done!==(b==95)) $fatal(1,"P2 V4 unexpected done beat=%0d",b);
            @(negedge clk); ready=0;
        end
    endtask

    task automatic p2_cancel(input bit use_reset, input int prefix);
        p2_start_packet();
        p2_drain(prefix);
        @(posedge clk); p2_check_beat(prefix,0);
        @(negedge clk);
        rst_n=!use_reset;
        abort=!use_reset;
        @(posedge clk); #1;
        if ({valid,active,done,index,dut.high_half} !== '0)
            $fatal(1,"P2 V4 failed cancellation reset=%b prefix=%0d",use_reset,prefix);
        @(negedge clk); abort=0; rst_n=1;
        p2_start_packet();
        @(posedge clk); p2_check_beat(0,0);
        // Finish the restarted packet and require a fresh complete sequence.
        @(negedge clk); p2_drain(96);
    endtask

    task automatic run_p2_tx;
        if (!$value$plusargs("P2_EXPECT=%d", p2_expect) || p2_expect!=45 ||
            p2_expect!=cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT ||
            cnn_r4_contract_pkg::PHYSICAL_CLASS_COUNT!=48)
            $fatal(1, "P2_PROFILE V4 requested=%0d compiled=%0d",
                   p2_expect,cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT);
        for (int c=0;c<48;c++) p2_patterns[c]={c%2 ? 32'hffee0000+32'(c) : 32'h12340000+32'(c),
                                              32'hface0000-32'(3*c)};
        p2_accepted=0;
        repeat(4) @(negedge clk); rst_n=1;
        p2_start_packet();
        p2_drain(96);
        for (int kind=0;kind<2;kind++) begin
            p2_cancel(1'(kind),0);
            p2_cancel(1'(kind),1);
            p2_cancel(1'(kind),95);
        end
        if (p2_accepted!=864 || valid!==1'b0 || active!==1'b0)
            $fatal(1,"P2 V4 accepted across complete/cancelled packets=%0d",p2_accepted);
        repeat(2) begin
            @(negedge clk);
            if ({valid,done,active} !== 3'b000) $fatal(1,"P2 V4 duplicate completion");
        end
        $display("P2 PASS V4 unit profile=%0d beats-per-complete=96 total-accepted=%0d cancellations=6",
                 p2_expect,p2_accepted);
    endtask

    initial begin
        p2_tx_mode=$test$plusargs("P2_EGRESS");
        if (p2_tx_mode) begin
            run_p2_tx();
            $finish;
        end
        repeat(4) @(negedge clk);rst_n=1;start=1;@(negedge clk);start=0;
        repeat(10) @(negedge clk); // ready low before first beat
        while(active) begin
            @(negedge clk);cycle_count++;
            if(last && !final_stall_done) begin
                ready=0;repeat(16) @(negedge clk);final_stall_done=1;
            end
            ready=(cycle_count%7>=3);
        end
        $display("TX observation complete raw_transfers=%0d done=%b",beats,done);
        @(negedge clk);ready=0;start=1;@(negedge clk);start=0;repeat(5) @(negedge clk);
        abort=1;@(negedge clk);abort=0;
        start=1;@(negedge clk);start=0;ready=1;repeat(3) @(negedge clk);
        rst_n=0;repeat(3) @(negedge clk);rst_n=1;repeat(5) @(negedge clk);$finish;
    end

    initial begin #100000;
        if (p2_tx_mode) $fatal(1,"P2 V4 watchdog");
        $display("WATCHDOG: observation window ended; inspect pending states/traffic"); $finish; end
    initial if($test$plusargs("WAVES")) begin $dumpfile("tb_axis_egress.vcd"); $dumpvars(0,tb_axis_egress); end
endmodule
