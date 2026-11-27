`timescale 1ns/1ps
// Application-side harness uses REAL control/RX/core/TX modules. Direct writes
// stimulate the application commit interface;there is NO replacement AXI slave.
module cnn_r4_application_fixture;

    import cnn_r4_synthetic_pkg::*;
    logic clk=0;
    always #5 clk=~clk;
    logic rst_n=0,commit=0,read_accept=0,native_fault=0;
    logic [5:0] wa=0;
    logic [31:0] wd=0;
    logic [3:0] ws=0;
    wire start,abort,clear,app_error,busy;
    wire [7:0] app_error_code;
    wire [1:0] mode;
    wire [31:0] expected,status,diagnostic,rs,rd,rl,rh;
    wire [63:0] cycles;
    logic [31:0] si_data=0;
    logic [3:0] si_strb=15;
    logic si_valid=0,si_last=0;
    wire si_ready,wv,wr,pbegin,pdone,rxe,rxa;
    wire [63:0] word,score;
    wire [15:0] address;
    wire [1:0] wm,pm;
    wire [7:0] rxcode;
    wire [23:0] received;
    wire txstart,txactive,txdone;
    wire [5:0] score_index;
    wire [31:0] mo_data;
    wire [3:0] mo_strb;
    wire mo_valid,mo_last;
    logic automatic_ready=0;
    bit p2_manual_ready, p2_ready;
    wire mo_ready = p2_manual_ready ? p2_ready : automatic_ready;
    wire [2:0] layer;
    integer output_beats=0,cycle_count=0;

    cnn_r4_ctrl_adapter control(
        .clk(clk),
        .rst_n(rst_n),
        .write_commit_i(commit),
        .write_address_i(wa),
        .write_data_i(wd),
        .write_strobe_i(ws),
        .native_write_fault_i(native_fault),
        .read_accept_i(read_accept),
        .status_i(status),
        .diagnostic_i(diagnostic),
        .perf_cycles_i(cycles),
        .input_present_i(si_valid),
        .start_o(start),
        .abort_o(abort),
        .clear_o(clear),
        .mode_o(mode),
        .expected_bytes_o(expected),
        .application_error_o(app_error),
        .application_error_code_o(app_error_code),
        .status_snapshot_o(rs),
        .diagnostic_snapshot_o(rd),
        .perf_low_snapshot_o(rl),
        .perf_high_snapshot_o(rh)
    );

    cnn_r4_axis_ingress ingress(
        .clk(clk),
        .rst_n(rst_n),
        .abort_i(abort),
        .start_i(start),
        .inference_busy_i(busy),
        .mode_i(mode),
        .expected_bytes_i(expected),
        .tdata_i(si_data),
        .tstrb_i(si_strb),
        .tvalid_i(si_valid),
        .tlast_i(si_last),
        .tready_o(si_ready),
        .word_valid_o(wv),
        .word_ready_i(wr),
        .word_data_o(word),
        .word_address_o(address),
        .word_mode_o(wm),
        .packet_begin_o(pbegin),
        .packet_done_o(pdone),
        .error_o(rxe),
        .active_o(rxa),
        .packet_mode_o(pm),
        .error_code_o(rxcode),
        .accepted_beats_o(received)
    );

    cnn_r4_accel_core core(
        .clk(clk),
        .rst_n(rst_n),
        .start_i(start),
        .abort_i(abort),
        .clear_i(clear),
        .load_active_i(rxa),
        .input_present_i(si_valid),
        .word_valid_i(wv),
        .word_ready_o(wr),
        .word_data_i(word),
        .word_address_i(address),
        .word_mode_i(wm),
        .packet_begin_i(pbegin),
        .packet_done_i(pdone),
        .packet_mode_i(pm),
        .ingress_error_i(rxe),
        .ingress_error_code_i(rxcode),
        .application_error_i(app_error),
        .application_error_code_i(app_error_code),
        .accepted_beats_i(received),
        .output_start_o(txstart),
        .output_active_i(txactive),
        .output_done_i(txdone),
        .score_index_i(score_index),
        .score_o(score),
        .busy_o(busy),
        .status_o(status),
        .diagnostic_o(diagnostic),
        .perf_cycles_o(cycles),
        .layer_o(layer)
    );

    cnn_r4_axis_egress egress(
        .clk(clk),
        .rst_n(rst_n),
        .abort_i(abort),
        .start_i(txstart),
        .score_index_o(score_index),
        .score_i(score),
        .active_o(txactive),
        .done_o(txdone),
        .tdata_o(mo_data),
        .tstrb_o(mo_strb),
        .tvalid_o(mo_valid),
        .tlast_o(mo_last),
        .tready_i(mo_ready)
    );

    task automatic reset_all;
        rst_n=0;
        repeat(4) @(negedge clk);
        rst_n=1;
        repeat(3) @(negedge clk);
    endtask

    task automatic app_write(
        input logic [5:0] a,
        input logic [31:0] d,
        input logic [3:0] strb=15
    );
        @(negedge clk);
        wa=a;
        wd=d;
        ws=strb;
        commit=1;
        @(negedge clk);
        commit=0;
        repeat(3) @(negedge clk);
    endtask

    task automatic observe_status;
        @(negedge clk);
        read_accept=1;
        @(negedge clk);
        read_accept=0;
        $display("APP status=%h diagnostic=%h perf_snapshot=%h%h",rs,rd,rh,rl);
    endtask

    task automatic send_packet(input integer m);
        app_write(4,32'(m));app_write(8,32'(beats(m)*4));
        $display("APP sending mode=%0d beats=%0d",m,beats(m));
        for(int b=0;b<beats(m);b++) begin
            @(negedge clk);
            si_data=payload(m,b);
            si_strb=15;
            si_valid=1;
            si_last=(b==beats(m)-1);
            do @(posedge clk);while(!si_ready);
            @(negedge clk);
            si_valid=0;
            si_last=0;
            if(b%8192==0) begin
                $display("APP input mode=%0d beat=%0d",m,b);
            end
        end
        repeat(5) @(negedge clk);
        observe_status();
    endtask

    task automatic load_all;
        for(int m=1;m<=3;m++) begin
            send_packet(m);
        end
    endtask

    always @(negedge clk) begin
        cycle_count++;
        automatic_ready=(cycle_count%13>=5); // stalls before/between score halves and near LAST
    end

    always @(posedge clk) if(rst_n) begin
        if(mo_valid && mo_ready) begin
            $display("APP raw output beat=%0d class=%0d data=%h strb=%h last=%b",output_beats,score_index,mo_data,mo_strb,mo_last);
            output_beats++;
        end

        if(rxe || app_error) begin
            $display("APP event rx_error=%b rxcode=%h application_error=%b appcode=%h",rxe,rxcode,app_error,app_error_code);
        end
    end

endmodule
