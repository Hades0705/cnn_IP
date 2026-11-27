`timescale 1ns/1ps
// Legacy stimulus and opt-in P2 self-checks.
module tb_cnn_application;

    cnn_r4_application_fixture f();

    import cnn_r4_synthetic_pkg::*;

    localparam int CONV0_WORDS = 8192;
    bit conv0_mode, trace_enabled;
    int trace_y = 0, trace_x = 0, trace_lane = 0;
    string case_dir;
    int beats_seen[1:3], words_seen[1:3], last_seen[1:3], packets_done[1:3];
    int issues, updates, writes;
    bit [CONV0_WORDS-1:0] written;

    // Load the Path B binary bytes directly. $fread places the first byte in
    // the MSB of the packed vector; AXIS places the first byte in bits 7:0.
    task automatic send_case_packet(input int m, input string filename);
        string path;
        int fd, count;
        logic [31:0] raw;
        path = {case_dir, "/", filename};
        fd = $fopen(path, "rb");
        if (!fd) $fatal(1, "CONV0 cannot open %s", path);
        $display("CONV0 packet mode=%0d input=%s", m, path);
        f.app_write(4, 32'(m));
        f.app_write(8, 32'(beats(m)*4));
        for (int b = 0; b < beats(m); b++) begin
            count = $fread(raw, fd);
            if (count != 4) $fatal(1, "CONV0 short input %s at beat %0d", path, b);
            @(negedge f.clk);
            f.si_data = {raw[7:0], raw[15:8], raw[23:16], raw[31:24]};
            f.si_strb = 4'hf;
            f.si_last = (b == beats(m)-1);
            f.si_valid = 1;
            do @(posedge f.clk); while (f.si_ready !== 1'b1);
            @(negedge f.clk);
            f.si_valid = 0;
            f.si_last = 0;
        end
        if ($fgetc(fd) != -1) $fatal(1, "CONV0 extra input bytes in %s", path);
        $fclose(fd);
        repeat (5) @(negedge f.clk);
    endtask

    // Check capture completeness, not arithmetic. Sample actual RAM inputs
    // on their write edge, including the load mux selection in the core.
    always @(posedge f.clk) if (conv0_mode && f.rst_n) begin : observe_transactions
        int m, index;
        logic [63:0] data;
        if (f.rxe || f.app_error || f.core.address_fault || f.status[3])
            $fatal(1, "CONV0 runtime error status=%h diag=%h rx=%h app=%h",
                   f.status, f.diagnostic, f.rxcode, f.app_error_code);
        if (f.si_valid && f.si_ready) begin
            m = int'(f.mode);
            if (m < 1 || m > 3) $fatal(1, "CONV0 unexpected accepted beat mode=%b", f.mode);
            beats_seen[m]++;
            if (f.si_last) begin
                last_seen[m]++;
                $display("CONV0 AXIS TLAST mode=%0d beat=%0d", m, beats_seen[m]-1);
                if (beats_seen[m] != beats(m)) $fatal(1, "CONV0 TLAST at wrong beat");
            end
        end
        if (f.pdone) begin
            packets_done[int'(f.pm)]++;
            $display("CONV0 packet_done mode=%0d accepted_beats=%0d", f.pm, f.received);
        end

        m = 0;
        index = 0;
        data = 0;
        if (f.core.weight_memory.write_i) begin
            m = 1;
            index = int'({f.core.weight_memory.write_address_i, f.core.weight_memory.write_bank_i});
            data = f.core.weight_memory.write_data_i;
        end else if (f.core.parameter_memory.write_i) begin
            m = 2;
            index = int'(f.core.parameter_memory.write_word_i);
            data = f.core.parameter_memory.write_data_i;
        end else if (f.core.feature_memory.write_i && !f.busy) begin
            m = 3;
            index = int'(f.core.feature_memory.write_address_i);
            data = f.core.feature_memory.write_data_i;
            if (f.core.feature_memory.write_bank_i !== 1'b0)
                $fatal(1, "CONV0 image write did not target bank 0");
        end
        if (m != 0) begin
            if (!f.wv || !f.wr || f.wm != m || index != words_seen[m])
                $fatal(1, "CONV0 unexpected RAM load mode=%0d index=%0d expected=%0d",
                       m, index, words_seen[m]);
            if (index == 0 || index == beats(m)/2-1)
                $display("CONV0 RAM load mode=%0d word=%0d data=%016h", m, index, data);
            words_seen[m]++;
        end

        if (f.busy && f.layer == 0) begin
            if (f.core.tiles.issue) issues++;
            if (f.core.tiles.pe_valid) updates++;
            if (f.core.feature_memory.write_i) begin
                index = int'(f.core.feature_memory.write_address_i);
                if ($isunknown(f.core.feature_memory.write_address_i) ||
                    f.core.feature_memory.write_bank_i !== 1'b1 ||
                    index >= CONV0_WORDS)
                    $fatal(1, "CONV0 invalid writeback bank=%b address=%h",
                           f.core.feature_memory.write_bank_i, f.core.feature_memory.write_address_i);
                if (written[index]) $fatal(1, "CONV0 duplicate writeback address %0d", index);
                written[index] = 1;
                writes++;
            end
        end
    end

    // Trace one tile and output channel. Save issue tags because kh/kw
    // may advance independently of the registered PE result.
    bit traced_issue;
    int issue_mtile, issue_ntile, issue_kh, issue_kw;
    always @(posedge f.clk) if (conv0_mode && trace_enabled && f.rst_n) begin : trace_tile
        bit selected, traced_update;
        int tag;
        selected = f.busy && f.layer == 0 && f.core.tiles.ytile == trace_y &&
                   f.core.tiles.xtile == trace_x;
        traced_update = traced_issue && f.core.tiles.pe_valid;
        tag = int'(f.core.tiles.pe_position);
        if (traced_update)
            $display("CONV0 PE layer=0 mt=%0d nt=%0d kh=%0d kw=%0d valid=1 pos=%0d c=%0d dot=%0d psum_before=%0d",
                     issue_mtile, issue_ntile, issue_kh, issue_kw, tag, trace_lane,
                     $signed(f.core.tiles.dots[trace_lane*19+:19]), f.core.tiles.psums.sums[tag][trace_lane]);
        traced_issue = selected && f.core.tiles.issue;
        if (traced_issue) begin
            issue_mtile = int'(f.core.tiles.mtile);
            issue_ntile = int'(f.core.tiles.ntile);
            issue_kh = int'(f.core.tiles.kh);
            issue_kw = int'(f.core.tiles.kw);
            $display("CONV0 FETCH mt=%0d nt=%0d kh=%0d kw=%0d pos=%0d act=%016h weight=%016h",
                     issue_mtile, issue_ntile, issue_kh, issue_kw, f.core.tiles.position,
                     f.core.tiles.activation, f.core.tiles.weight_q[trace_lane*64+:64]);
        end
        if (selected) begin
            if (f.core.fread)
                $display("CONV0 HALO READ bank=%0d addr=%0d", f.core.frbank, f.core.fraddress);
            if (f.core.fwrite)
                $display("CONV0 WRITE bank=%0d addr=%0d data=%016h",
                         f.core.fwbank, f.core.fwaddress, f.core.fwdata);
            if (f.core.tiles.lane == trace_lane) begin
                if (f.core.tiles.post.valid_i)
                    $display("CONV0 POST IN y=%0d x=%0d c=%0d acc=%0d bias=%0d M=%0d shift=%0d",
                             trace_y+int'(f.core.tiles.read_position)/8,
                             trace_x+int'(f.core.tiles.read_position)%8, trace_lane,
                             f.core.tiles.post.accumulator_i, f.core.tiles.post.bias_i,
                             f.core.tiles.post.multiplier_i, f.core.tiles.post.shift_i);
                if (f.core.tiles.pool.valid_i)
                    $display("CONV0 POOL IN y=%0d x=%0d out_y=%0d out_x=%0d c=%0d sample=%0d biased=%0d requant=%0d sat=%0d relu=%0d",
                             trace_y+int'(f.core.tiles.read_position)/8,
                             trace_x+int'(f.core.tiles.read_position)%8,
                             trace_y/2, trace_x/2+int'(f.core.tiles.pcol), trace_lane,
                             f.core.tiles.pool.sample_index_i, f.core.tiles.biased,
                             f.core.tiles.post.product_q[63] ? -$signed(f.core.tiles.post.rounded) :
                                                              $signed(f.core.tiles.post.rounded),
                             f.core.tiles.post.saturated, f.core.tiles.pool.sample_i);
                if (f.core.tiles.pool_valid)
                    $display("CONV0 POOL OUT y=%0d x=%0d c=%0d max=%0d",
                             trace_y/2, trace_x/2+int'(f.core.tiles.pcol), trace_lane,
                             f.core.tiles.pool_value);
            end
        end
        if (traced_update) begin
            #1; // Read the new sum after the PSUM bank's nonblocking write.
            $display("CONV0 PSUM COMMIT pos=%0d c=%0d psum_after=%0d",
                     tag, trace_lane, f.core.tiles.psums.sums[tag][trace_lane]);
        end
    end

    task automatic run_conv0;
        int fd;
        logic [63:0] stored;
        issues = 0;
        updates = 0;
        writes = 0;
        written = '0;
        for (int m = 1; m <= 3; m++) begin
            beats_seen[m] = 0;
            words_seen[m] = 0;
            last_seen[m] = 0;
            packets_done[m] = 0;
        end
        trace_enabled = $test$plusargs("CONV0_TRACE");
        if ($value$plusargs("CONV0_Y=%d", trace_y)) begin end
        if ($value$plusargs("CONV0_X=%d", trace_x)) begin end
        if ($value$plusargs("CONV0_LANE=%d", trace_lane)) begin end
        if (trace_enabled && (trace_y < 0 || trace_y > 126 || trace_y%2 ||
            trace_x < 0 || trace_x > 120 || trace_x%8 || trace_lane < 0 || trace_lane > 15))
            $fatal(1, "CONV0 trace requires a valid 2x8 tile origin and lane 0..15");
        f.reset_all();
        if ($value$plusargs("CONV0_CASE=%s", case_dir)) begin
            send_case_packet(1, "weights.bin");
            send_case_packet(2, "params.bin");
            send_case_packet(3, "image.bin");
        end else begin
            $display("CONV0 synthetic R4 payloads; no matching Path B reference selected");
            f.load_all();
        end
        for (int m = 1; m <= 3; m++) begin
            $display("CONV0 load summary mode=%0d beats=%0d words=%0d last=%0d done=%0d",
                     m, beats_seen[m], words_seen[m], last_seen[m], packets_done[m]);
            if (beats_seen[m] != beats(m) || words_seen[m] != beats(m)/2 ||
                last_seen[m] != 1 || packets_done[m] != 1)
                $fatal(1, "CONV0 incomplete load mode=%0d", m);
        end
        if (f.status[6:4] !== 3'b111 || f.status[3] !== 1'b0)
            $fatal(1, "CONV0 stores not ready status=%h", f.status);
        f.app_write(0, 1, 1);
        if (f.busy !== 1'b1) $fatal(1, "CONV0 START was not accepted");

        // Sample done at the falling edge after its NBA update. At this point
        // the last bank-1 write has committed and the scheduler still owns layer 0.
        do @(negedge f.clk); while (f.core.layer_done !== 1'b1);
        if (f.layer !== 3'd0 || f.core.layer_start !== 1'b0 ||
            writes != CONV0_WORDS || written !== {CONV0_WORDS{1'b1}})
            $fatal(1, "CONV0 incomplete capture layer=%0d writes=%0d", f.layer, writes);
        fd = $fopen("conv0_rtl.i8.bin", "wb");
        if (!fd) $fatal(1, "CONV0 cannot open conv0_rtl.i8.bin");
        for (int a = 0; a < CONV0_WORDS; a++) begin
            stored = f.core.feature_memory.g_bank[1].memory[a];
            if ($isunknown(stored)) begin
                $fclose(fd);
                $fatal(1, "CONV0 unknown feature data at address %0d", a);
            end
            // Physical address order, byte 0 first: contiguous HWC signed INT8.
            for (int b = 0; b < 8; b++) $fwrite(fd, "%c", stored[b*8+:8]);
        end
        $fclose(fd);
        $display("CONV0_CAPTURE_COMPLETE issues=%0d updates=%0d bank=1 words=%0d bytes=65536 file=conv0_rtl.i8.bin",
                 issues, updates, writes);
    endtask

    // The opt-in P2 modes use independent stimulus and never change the R5 paths.
    string p2_mode;
    int p2_expect;
    bit p2_monitor;
    int p2_beats[1:3], p2_done_packets[1:3], p2_writes;
    int p2_issues, p2_retires, p2_gap_events, p2_updates, p2_tx_beats;
    bit [15:0] p2_positions[0:47];
    logic [63:0] p2_scores[0:47];
    longint signed p2_running_sum[0:47];
    int p2_last_gap_class = -1;
    bit p2_pending_dot;
    logic [3:0] p2_pending_position;
    int p2_dots[0:15];
    int p2_pool_writes[0:4];
    bit [8191:0] p2_pool_seen[0:4];
    int p2_ram_group;
    wire [63:0] p2_stored[0:15];

    for (genvar b=0; b<16; b++) begin : g_p2_readback
        assign p2_stored[b] = f.core.weight_memory.g_bank[b].memory[p2_ram_group];
    end

    function automatic int p2_kernel(input int c);
        case (c)
            42: return 3;
            43: return -5;
            44: return 7;
            45: return -9;
            46: return 11;
            47: return -13;
            default: return 0;
        endcase
    endfunction

    function automatic int p2_bias(input int c);
        return c >= 45 ? c + 1 : 0;
    endfunction

    function automatic logic [63:0] p2_weight(input int group_id, bank_id);
        logic [63:0] data;
        data = '0;
        if (p2_mode == "loader") begin
            for (int b=0; b<8; b++)
                data[b*8+:8] = b%2 ? 8'(bank_id+b+1) : 8'(-(1+(group_id+b)%101));
        end else begin
            // Group is base + 4 for the center kernel in ntile 0.
            if (bank_id == 0 && (group_id==4 || group_id==13 || group_id==49 ||
                                group_id==193 || group_id==769)) data[7:0]=1;
            if (group_id==2209) data[7:0]=8'(p2_kernel(32+bank_id));
        end
        return data;
    endfunction

    function automatic logic [63:0] p2_expected_weight(input int group_id, bank_id);
        logic [63:0] word;
        word = p2_weight(group_id, bank_id);
        if (group_id < 9) return {40'b0, word[23:0]};
        return (group_id >= 2205 && bank_id+32 >= p2_expect) ? 64'd0 : word;
    endfunction

    function automatic logic [31:0] p2_payload(input int mode_id, beat);
        logic [63:0] weight;
        int pixel, channel;
        case (mode_id)
            1: begin
                weight = p2_weight(beat/32, (beat/2)%16);
                return beat%2 ? weight[63:32] : weight[31:0];
            end
            2: begin
                channel = beat/4;
                case (beat%4)
                    0: return channel>=368 ? 32'(p2_bias(channel-368)) : 32'd0;
                    1: return channel<368 ? 32'd1 : 32'd0;
                    default: return 0;
                endcase
            end
            3: begin
                pixel = beat/2;
                return beat%2 ? 32'd0 : 32'(1+4*(pixel/4096)+(pixel%128)/32);
            end
            default: return 0;
        endcase
    endfunction

    task automatic p2_send(input int m);
        f.app_write(4, 32'(m));
        f.app_write(8, 32'(4*beats(m)));
        for (int b=0; b<beats(m); b++) begin
            @(negedge f.clk);
            f.si_data = p2_payload(m,b);
            f.si_strb = 4'hf;
            f.si_last = (b==beats(m)-1);
            f.si_valid = 1;
            do @(posedge f.clk); while (f.si_ready !== 1'b1);
            @(negedge f.clk);
            f.si_valid = 0;
            f.si_last = 0;
        end
        repeat (5) @(negedge f.clk);
    endtask

    task automatic p2_read_oracle;
        int fd, classes, class_fields, profile_fields, value;
        string path, line, profile, expected_id;
        logic [63:0] raw;
        expected_id = "TT100K45";
        if (!$value$plusargs("P2_CASE=%s", case_dir))
            $fatal(1, "P2_PROFILE missing P2_CASE");
        path = {case_dir, "/case.json"};
        fd = $fopen(path, "r");
        if (!fd) $fatal(1, "P2_PROFILE cannot open %s", path);
        classes = 0; class_fields = 0; profile_fields = 0;
        while ($fgets(line, fd)) begin
            if ($sscanf(line, " \"num_classes\": %d", value)==1) begin
                classes = value;
                class_fields++;
            end
            if ($sscanf(line, " \"profile_id\": \"%s", profile)==1) begin
                profile_fields++;
                if (profile != {expected_id, "\","})
                    $fatal(1, "P2_PROFILE case profile token %s does not match %s", profile, expected_id);
            end
        end
        $fclose(fd);
        if (class_fields!=1 || profile_fields!=1 || classes!=p2_expect)
            $fatal(1, "P2_PROFILE artifact classes=%0d expected=%0d", classes, p2_expect);
        $display("P2_ORACLE case=%s profile=%s", case_dir, expected_id);
        fd = $fopen({case_dir,"/scores_expected.bin"}, "rb");
        if (!fd) $fatal(1, "P2 cannot open expected score payload");
        for (int c=0; c<48; c++) begin
            if ($fread(raw,fd)!=8) $fatal(1, "P2 short oracle at score %0d", c);
            for (int b=0; b<8; b++) p2_scores[c][8*b+:8] = raw[63-8*b-:8];
        end
        if ($fgetc(fd)!=-1) $fatal(1, "P2 extra oracle bytes");
        $fclose(fd);
    endtask

    always @(posedge f.clk) if (p2_monitor && f.rst_n) begin : p2_observe
        int m, g, b, c, p, y, x, site, dot, width, groups, addr, level, pixel, region;
        logic [63:0] expected_pool;
        logic [63:0] expected_word;
        if (f.rxe || f.app_error || f.core.address_fault || f.status[3])
            $fatal(1, "P2 application fault status=%h diagnostic=%h", f.status, f.diagnostic);
        if (f.si_valid && f.si_ready) begin
            m = int'(f.mode);
            if (m<1 || m>3 || f.si_strb!==4'hf ||
                f.si_last!==(p2_beats[m]==beats(m)-1))
                $fatal(1, "P2 RX mode=%0d strobe=%h last=%b", m, f.si_strb, f.si_last);
            p2_beats[m]++;
        end
        if (f.pdone) p2_done_packets[int'(f.pm)]++;
        if (f.core.weight_memory.write_i) begin
            g = int'(f.core.weight_memory.write_address_i);
            b = int'(f.core.weight_memory.write_bank_i);
            if ($isunknown({f.core.weight_memory.write_address_i,f.core.weight_memory.write_bank_i}) ||
                !f.wv || !f.wr || f.wm!=1 || g*16+b!=p2_writes || p2_writes>=37584)
                $fatal(1, "P2 weight commit index=%0d group=%0d bank=%0d", p2_writes, g, b);
            if (p2_mode!="golden") begin
                expected_word = p2_expected_weight(g,b);
                if (f.core.weight_memory.write_data_i!==expected_word)
                    $fatal(1, "P2 V1 group=%0d bank=%0d expected=%h got=%h",
                           g,b,expected_word,f.core.weight_memory.write_data_i);
            end
            p2_writes++;
        end
        if (p2_mode=="analytic" && f.busy && f.layer<5) begin
            level = int'(f.layer);
            width = 64 >> level;
            groups = level<3 ? 2 << level : 16;
            if (f.core.fwrite) begin
                addr = int'(f.core.fwaddress);
                if ($isunknown({f.core.fwaddress,f.core.fwbank}) || addr>=width*width*groups ||
                    f.core.fwbank!==1'(1-level%2) || p2_pool_seen[level][addr])
                    $fatal(1, "P2 V5 pool address layer=%0d addr=%0d bank=%b", level,addr,f.core.fwbank);
                pixel = addr/groups;
                region = width/4;
                expected_pool = addr%groups==0 ? 64'(1+4*((pixel/width)/region)+(pixel%width)/region) : 64'd0;
                if (f.core.fwdata!==expected_pool)
                    $fatal(1, "P2 V5 pool layer=%0d address=%0d expected=%h got=%h",
                           level,addr,expected_pool,f.core.fwdata);
                p2_pool_seen[level][addr] = 1;
                p2_pool_writes[level]++;
            end
            if (f.core.layer_done && p2_pool_writes[level]!=width*width*groups)
                $fatal(1, "P2 V5 pool count layer=%0d expected=%0d got=%0d",
                       level,width*width*groups,p2_pool_writes[level]);
        end
        if (p2_last_gap_class>=0) begin
            c = p2_last_gap_class;
            if (f.core.gap.sums[c]!==p2_running_sum[c])
                $fatal(1, "P2 V3 GAP commit class=%0d expected=%0d got=%0d",
                       c,p2_running_sum[c],$signed(f.core.gap.sums[c]));
            p2_last_gap_class = -1;
            p2_updates++;
        end
        if (f.busy && f.layer==5) begin
            if (f.core.tiles.pe_valid) p2_retires++;
            if (p2_mode=="analytic") begin
                if (f.core.tiles.pe_valid!==p2_pending_dot)
                    $fatal(1, "P2 V3 PE retire valid expected=%b got=%b", p2_pending_dot,f.core.tiles.pe_valid);
                if (p2_pending_dot) begin
                    if (f.core.tiles.pe_position!==p2_pending_position || f.core.tiles.clear_psums)
                        $fatal(1, "P2 V3 PSUM update position expected=%0d got=%0d",
                               p2_pending_position,f.core.tiles.pe_position);
                    for (int lane=0; lane<16; lane++)
                        if ($signed(f.core.tiles.dots[lane*19+:19])!==19'(p2_dots[lane]))
                            $fatal(1, "P2 V3 PE result position=%0d lane=%0d expected=%0d got=%0d",
                                   p2_pending_position,lane,p2_dots[lane],$signed(f.core.tiles.dots[lane*19+:19]));
                end
                p2_pending_dot = f.core.tiles.issue;
            end
            if (f.core.tiles.issue) begin
                p2_issues++;
                if (p2_mode=="analytic") begin
                    p = int'(f.core.tiles.position);
                    y = int'(f.core.tiles.ytile)+p/8+int'(f.core.tiles.kh)-1;
                    x = int'(f.core.tiles.xtile)+p%8+int'(f.core.tiles.kw)-1;
                    site = (y>=0 && y<4 && x>=0 && x<4 && f.core.tiles.ntile==0) ? 1+y*4+x : 0;
                    if (f.core.tiles.activation!==64'(site))
                        $fatal(1, "P2 V3 PE activation y=%0d x=%0d expected=%0d got=%h",
                               y,x,site,f.core.tiles.activation);
                    g = 1917+144*int'(f.core.tiles.mtile)+9*int'(f.core.tiles.ntile)+
                        3*int'(f.core.tiles.kh)+int'(f.core.tiles.kw);
                    p2_pending_position = 4'(p);
                    for (int lane=0; lane<16; lane++) begin
                        expected_word = p2_expected_weight(g,lane);
                        if (f.core.tiles.weight_q[lane*64+:64]!==expected_word)
                            $fatal(1, "P2 V3 PE weight group=%0d bank=%0d", g,lane);
                        p2_dots[lane] = site * int'($signed(expected_word[7:0]));
                    end
                end
            end
            if (f.core.gap_valid) begin
                c = int'(f.core.gap_class);
                p = int'(f.core.tiles.position);
                y = int'(f.core.tiles.ytile);
                if ($isunknown({f.core.gap_class,f.core.tiles.position,f.core.tiles.ytile,
                                f.core.tiles.xtile,f.core.gap_value}) ||
                    c>=48 || p%8>=4 || (y!=0 && y!=2) || f.core.tiles.xtile!=0 ||
                    f.core.tiles.inflight!=0 || f.core.tiles.pe_valid)
                    $fatal(1, "P2 V3 invalid GAP tag/position class=%0d y=%0d p=%0d", c,y,p);
                site = (y+p/8)*4+p%8;
                if (p2_positions[c][site])
                    $fatal(1, "P2 V3 duplicate class=%0d spatial=%0d", c,site);
                p2_positions[c][site] = 1;
                p2_gap_events++;

                if (p2_mode=="analytic") begin
                    dot = c<p2_expect ? p2_kernel(c)*(site+1) : 0;
                    if ($signed(f.core.tiles.post.accumulator_i)!==dot ||
                        $signed(f.core.gap_value)!==(dot+p2_bias(c)))
                        $fatal(1, "P2 V3 class=%0d site=%0d expected acc=%0d biased=%0d got=%0d/%0d",
                               c,site,dot,dot+p2_bias(c),
                               $signed(f.core.tiles.post.accumulator_i),$signed(f.core.gap_value));
                end
                if (c<p2_expect) begin
                    p2_last_gap_class = c;
                    // Analytic runs independently predict each contribution.
                    // Golden runs check accumulation of the observed RTL contributions.
                    if (p2_mode=="analytic") p2_running_sum[c] += 64'(dot+p2_bias(c));
                    else p2_running_sum[c] += 64'($signed(f.core.gap_value));
                end
                if ($test$plusargs("P2_TRACE") && c>=42)
                    $display("P2 GAP tag=%0d spatial=%0d acc=%0d biased=%0d",
                             c,site,$signed(f.core.tiles.post.accumulator_i),$signed(f.core.gap_value));
            end
            if (f.core.layer_done &&
                (p2_issues!=6912 || p2_retires!=6912 || p2_gap_events!=768 || p2_updates!=16*p2_expect))
                $fatal(1, "P2 V3 early done issues=%0d retires=%0d GAP=%0d updates=%0d",
                       p2_issues,p2_retires,p2_gap_events,p2_updates);
        end
        if (f.busy && (f.core.gap.clear_i || !f.core.gap.rst_n))
            $fatal(1, "P2 V3 premature GAP clear/reset");
        if (f.txactive && f.core.gap_valid) $fatal(1, "P2 V3 GAP write during output");
    end

    task automatic p2_capture;
        logic [31:0] expected_beat;
        logic [69:0] held;
        int cycle_count;
        p2_tx_beats=0;
        for (int b=0; b<96; b++) begin
            do @(negedge f.clk); while (f.mo_valid!==1'b1);
            expected_beat = b%2 ? p2_scores[b/2][63:32] : p2_scores[b/2][31:0];
            held = {f.score,f.score_index};
            cycle_count = (b==0 || b==1 || b==48 || b==95) ? 4 : 1;
            repeat (cycle_count) begin
                @(posedge f.clk);
                if (f.mo_valid!==1'b1 || f.mo_ready!==1'b0 || f.txdone!==1'b0 ||
                    f.mo_data!==expected_beat || f.mo_strb!==4'hf || f.mo_last!==(b==95) ||
                    {f.score,f.score_index}!==held || f.score_index!==6'(b/2) ||
                    f.egress.high_half!==1'(b%2))
                    $fatal(1, "P2 V4 stall beat=%0d expected=%h got=%h", b,expected_beat,f.mo_data);
                @(negedge f.clk);
            end
            f.p2_ready=1;
            @(posedge f.clk);
            if (f.mo_valid!==1'b1 || f.mo_ready!==1'b1 || f.txdone!==1'b0 ||
                f.mo_data!==expected_beat || f.mo_strb!==4'hf || f.mo_last!==(b==95))
                $fatal(1, "P2 V4 accept beat=%0d expected=%h got=%h", b,expected_beat,f.mo_data);
            p2_tx_beats++;
            #1;
            if (f.txdone!==(b==95)) $fatal(1, "P2 V4 done at beat=%0d",b);
            f.p2_ready=0;
        end
        @(posedge f.clk); // Core samples the registered TX done.
        repeat (4) begin
            @(negedge f.clk);
            if (f.mo_valid!==1'b0 || f.txdone!==1'b0 || f.busy!==1'b0 || f.status[2]!==1'b1)
                $fatal(1, "P2 V4 unexpected post-packet state status=%h", f.status);
        end
        $display("P2 PASS V4 integrated profile=%0d beats=%0d scores=48 stalls=0,1,48,95",
                 p2_expect,p2_tx_beats);
    endtask

    task automatic run_p2;
        int m;
        if (!$value$plusargs("P2_EXPECT=%d",p2_expect) || p2_expect!=45 ||
            p2_expect!=cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT ||
            cnn_r4_contract_pkg::PHYSICAL_CLASS_COUNT!=48)
            $fatal(1, "P2_PROFILE requested=%0d compiled=%0d physical=%0d",
                   p2_expect,cnn_r4_contract_pkg::LOGICAL_CLASS_COUNT,cnn_r4_contract_pkg::PHYSICAL_CLASS_COUNT);
        if (p2_mode!="loader" && p2_mode!="analytic" && p2_mode!="golden")
            $fatal(1, "P2 invalid P2_MODE=%s", p2_mode);
        $display("P2 profile=%0d physical=48 mode=%s", p2_expect,p2_mode);
        for (int c=0; c<48; c++) begin
            p2_positions[c]='0;
            p2_running_sum[c]=0;
            p2_scores[c]=c<p2_expect ? 64'(136*p2_kernel(c)) : 64'd0;
        end
        if (p2_mode=="golden") p2_read_oracle();
        f.p2_manual_ready=1;
        f.p2_ready=0;
        f.reset_all();
        for (int k=1; k<=3; k++) begin p2_beats[k]=0; p2_done_packets[k]=0; end
        p2_writes=0; p2_issues=0; p2_retires=0; p2_gap_events=0; p2_updates=0;
        p2_monitor=1;
        for (m=1; m<=(p2_mode=="loader"?1:3); m++) begin
            if (p2_mode=="golden") begin
                case (m)
                    1: send_case_packet(1,"weights.bin");
                    2: send_case_packet(2,"params.bin");
                    3: send_case_packet(3,"image.bin");
                    default: $fatal(1, "P2 unexpected mode=%0d", m);
                endcase
            end else p2_send(m);
            if (p2_beats[m]!=beats(m) || p2_done_packets[m]!=1 || f.status[3+m]!==1'b1)
                $fatal(1, "P2 incomplete load mode=%0d beats=%0d done=%0d status=%h",
                       m,p2_beats[m],p2_done_packets[m],f.status);
        end
        if (p2_writes!=37584) $fatal(1, "P2 expected 37584 writes, got %0d",p2_writes);
        if (p2_mode=="loader") begin
            for (int g=0; g<2349; g++) begin
                p2_ram_group=g;
                #1;
                for (int b=0; b<16; b++)
                    if (p2_stored[b]!==p2_expected_weight(g,b))
                        $fatal(1, "P2 V1 RAM group=%0d bank=%0d expected=%h got=%h",
                               g,b,p2_expected_weight(g,b),p2_stored[b]);
            end
            $display("P2 PASS V1 profile=%0d beats=%0d writes=%0d readbacks=37584",
                     p2_expect,p2_beats[1],p2_writes);
            return;
        end
        f.app_write(0,1,1);
        if (f.busy!==1'b1) $fatal(1, "P2 START rejected status=%h", f.status);
        p2_capture();
        for (int c=0; c<48; c++)
            if (p2_positions[c]!==16'hffff)
                $fatal(1, "P2 V3 missing spatial coverage tag=%0d seen=%h", c,p2_positions[c]);
        if (p2_gap_events!=768 || p2_updates!=16*p2_expect)
            $fatal(1, "P2 V3 insufficient GAP coverage");
        p2_monitor=0;
        if (p2_mode=="analytic") begin
            // Prove a real ABORT flushes a partially computed nonzero GAP sum.
            p2_send(3);
            f.app_write(0,1,1);
            do @(negedge f.clk); while (f.core.gap.sums[42]!==64'sd3);
            f.app_write(0,2,1);
            if (f.core.gap.sums[42]!==64'd0 || f.status[6:4]!==3'b000 ||
                f.status[3:1]!==3'b100 || f.mo_valid!==1'b0 || f.txdone!==1'b0)
                $fatal(1, "P2 V3 ABORT did not clear GAP and loaded-valid state");
            $display("P2 PASS V3 analytic profile=%0d issue=%0d retire=%0d GAP=%0d commits=%0d scores=48 abort=checked",
                     p2_expect,p2_issues,p2_retires,p2_gap_events,p2_updates);
            $display("P2 PASS V5 analytic profile=%0d pool-words=%0d,%0d,%0d,%0d,%0d",
                     p2_expect,p2_pool_writes[0],p2_pool_writes[1],p2_pool_writes[2],p2_pool_writes[3],p2_pool_writes[4]);
        end else
            $display("P2 PASS R0 profile=%0d GAP=%0d commits=%0d scores=48",
                     p2_expect,p2_gap_events,p2_updates);
    endtask

    initial begin
        if ($value$plusargs("P2_MODE=%s",p2_mode)) begin
            run_p2();
            $finish;
        end

        conv0_mode = $test$plusargs("CONV0_ONLY");

        if (conv0_mode) begin
            run_conv0();
            $finish;
        end

        $display("Application-side real full datapath;this does not validate the protected native AXI template");
        f.reset_all();
        f.app_write(0,1,0);f.app_write(0,1,1);f.observe_status(); // zero strobe and invalid start
        f.app_write(0,4,1);f.load_all();f.app_write(0,1,1);
        f.app_write(4,2,15); // observe ignored configuration while busy
        f.observe_status();f.app_write(0,4,1);

        if($test$plusargs("FULL")) begin
            wait(f.txdone);
            repeat(5) @(negedge f.clk);
            f.app_write(12,1,1);
            f.observe_status();
            f.send_packet(3);
            f.app_write(0,1,1);
            repeat(200) @(negedge f.clk);

        end else begin
            repeat(2500) @(negedge f.clk);
        end

        f.app_write(0,2,1);
        f.observe_status();
        $finish;

    end

    initial begin #1000000000;
        if (p2_mode!="") $fatal(1, "P2 watchdog mode=%s layer=%0d gap=%0d beats=%0d",
                                p2_mode,f.layer,p2_gap_events,p2_tx_beats);
        if (conv0_mode) $fatal(1, "CONV0 watchdog layer=%0d issues=%0d updates=%0d writes=%0d",
                               f.layer, issues, updates, writes);
        $display("WATCHDOG: observation window ended; inspect pending states/traffic"); $finish;
    end

    initial begin
        if($test$plusargs("WAVES")) begin
            $dumpfile("tb_cnn_application.vcd");
            $dumpvars(0,tb_cnn_application);
        end
    end
endmodule
