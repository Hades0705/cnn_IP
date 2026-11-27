`timescale 1ns/1ps
// STIMULUS ONLY;NOT_RUN;no oracle or automated correctness verdict.
module tb_tile_layer_scheduler;

    cnn_r4_application_fixture f();
    logic [2:0] previous_layer=0;
    integer issues[0:5];
    always @(posedge f.clk)
    if(f.rst_n) begin
        if(f.core.tiles.issue) issues[f.layer]++;

        if(f.layer!=previous_layer) begin
            $display("LAYER transition %0d -> %0d;issued previous=%0d",previous_layer,f.layer,issues[previous_layer]);
            previous_layer=f.layer;
        end

        if(f.core.tiles.clear_psums) $display("TILE clear layer=%0d mtile=%0d y=%0d x=%0d pending=%0d",
            f.layer,f.core.tiles.mtile,f.core.tiles.ytile,f.core.tiles.xtile,f.core.tiles.inflight);

    end
    initial begin
        for(int l=0;l<6;l++) issues[l]=0;
        f.reset_all();f.load_all();f.app_write(0,1,1);

        if($test$plusargs("FULL")) begin
            wait(f.txdone);repeat(4) @(negedge f.clk);
            for(int l=0;l<6;l++) $display("OBS layer=%0d total issued=%0d",l,issues[l]);
            f.app_write(12,1,1);f.observe_status();
        end else begin
            repeat(2500) @(negedge f.clk);
            f.app_write(0,2,1);f.observe_status(); // QUICK reset/abort after real initial tiles
        end
        $finish;
    end

    initial begin
        #1000000000;
        $display("WATCHDOG: observation window ended; inspect pending states/traffic");
        $finish;
    end

    initial
    if($test$plusargs("WAVES")) begin
        $dumpfile("tb_tile_layer_scheduler.vcd");
        $dumpvars(0,tb_tile_layer_scheduler);
    end
endmodule
