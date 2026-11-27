`timescale 1ns/1ps
// Legacy stimulus and opt-in P2 self-checks.
module tb_pool_gap;

    logic clk = 0;
    logic rst_n = 0, pv = 0, po, gv = 0, clear = 0;
    logic [1:0] si = 0;
    logic signed [7:0] sample = 0, maximum;
    logic [5:0] ci = 0, ri = 0;
    logic signed [31:0] biased = 0;
    logic [63:0] score;

    always #5 clk=~clk;
    cnn_r3_maxpool_2x2 pool(
        .clk(clk),
        .rst_n(rst_n),
        .valid_i(pv),
        .sample_index_i(si),
        .sample_i(sample),
        .valid_o(po),
        .maximum_o(maximum)
    );
    cnn_r3_gap_accumulator gap(
        .clk(clk),
        .rst_n(rst_n),
        .clear_i(clear),
        .valid_i(gv),
        .class_i(ci),
        .biased_i(biased),
        .read_class_i(ri),
        .score_o(score)
    );

    always @(posedge clk) begin
        #1;
        if(po) begin
            $display("pool result time=%0t maximum=%0d", $time, maximum);
        end
    end


    bit p2_gap_mode;
    int p2_expect;
    longint signed p2_sum[0:63];
    int p2_events;

    task automatic p2_read(input int tag);
        ri=6'(tag);
        #1;
        if (score!==64'(p2_sum[tag]))
            $fatal(1, "P2 V2 tag=%0d expected=%0d got=%0d",tag,p2_sum[tag],$signed(score));
    endtask

    task automatic p2_add(input int tag, input logic signed [31:0] value);
        @(negedge clk);
        gv=1; ci=6'(tag); biased=value;
        @(posedge clk);
        if (rst_n!==1'b1 || clear!==1'b0 || gv!==1'b1) $fatal(1, "P2 V2 invalid stimulus");
        p2_events++;
        if (tag<p2_expect) p2_sum[tag]+=$signed(value);
        #1;
        p2_read(tag);
    endtask

    task automatic p2_clear(input bit reset_path);
        @(negedge clk);
        // A simultaneous valid write must lose to clear or reset.
        gv=1; ci=6'd42; biased=32'sd999;
        clear=!reset_path;
        rst_n=!reset_path;
        @(posedge clk);
        #1;
        for (int c=0; c<64; c++) begin p2_sum[c]=0; p2_read(c); end
        @(negedge clk);
        gv=0; clear=0; rst_n=1;
    endtask

    task automatic run_p2_gap;
        int a[0:3]='{5,-3,0,2};
        int b[0:3]='{-7,2,0,1};
        int d[0:3]='{9,-4,0,2};
        if (!$value$plusargs("P2_EXPECT=%d", p2_expect) || p2_expect!=45 ||
            p2_expect!=cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT ||
            cnn_r4_contract_pkg::PHYSICAL_CLASS_COUNT!=48)
            $fatal(1, "P2_PROFILE V2 requested=%0d compiled=%0d",
                   p2_expect,cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT);
        p2_events=0;
        p2_clear(1);
        for (int p=0; p<16; p++) begin
            p2_add(0,32'sh7fffffff);
            p2_add(1,32'sh80000000);
            p2_add(42,a[p%4]);
            p2_add(43,b[p%4]);
            p2_add(44,d[p%4]);
            for (int c=45; c<48; c++) p2_add(c,c+p+1);
        end
        @(negedge clk); gv=0;
        if (p2_sum[42]!=16 || p2_sum[43]!=-64'sd16 ||
            p2_sum[44]!=64'sd28 || p2_sum[0]!=64'sd34359738352 ||
            p2_sum[1]!=-64'sd34359738368)
            $fatal(1, "P2 V2 inconsistent independent expectations");
        for (int c=0; c<48; c++) p2_read(c);
        p2_read(48); p2_read(63);
        p2_add(63,32'sd321);
        p2_clear(0);
        p2_add(42,-32'sd7);
        p2_clear(1);
        p2_add(42,32'sd3);
        @(negedge clk); gv=0; p2_read(42);
        if (p2_events!=131) $fatal(1, "P2 V2 event count=%0d", p2_events);
        $display("P2 PASS V2 profile=%0d events=%0d wide-and-reset=checked",p2_expect,p2_events);
    endtask

    initial begin
        p2_gap_mode=$test$plusargs("P2_GAP");
        if (p2_gap_mode) begin
            run_p2_gap();
            $finish;
        end
        $display("Inspect pool sample association and signedINT64 class sums/padded lanes; no score oracle");
        repeat(3) @(negedge clk);rst_n=1;
        for(int window=0; window<4; window++) begin
            for(int s=0; s<4; s++) begin
                pv=1;
                si=2'(s);
                sample=8'(window*31-s*17);
                @(negedge clk);
            end
        end

        pv=0;

        for(int c=0;c<48;c++) begin
            for(int p=0;p<16;p++) begin
                gv=1;
                ci=6'(c);
                biased = (c==0) ? 32'sh7fffffff : 32'((c-24)*(p+1));
                @(negedge clk);
            end
        end

        gv=0;

        for(int c=0;c<48;c++) begin
            ri=6'(c);
            #1;
            $display("GAP class=%0d signed_score=%0d", c, $signed(score));
        end

        @(negedge clk);
        clear=1;
        @(negedge clk);
        clear=0;
        ri=0;

        #1;

        $display("GAP after clear class0=%0d", $signed(score));
        $finish;
    end

    initial begin
        #200000;
        if (p2_gap_mode) $fatal(1,"P2 V2 watchdog");
        $display("WATCHDOG: observation window ended; inspect signals/traffic manually");
        $finish;
    end

    initial begin
        if($test$plusargs("WAVES")) begin
            $dumpfile("tb_pool_gap.vcd");
            $dumpvars(0, tb_pool_gap);
        end
    end
endmodule

