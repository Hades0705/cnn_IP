module cnn_r3_input_tile(
    input logic clk,rst_n,
    input logic request_i,
    output logic request_ready_o,complete_o,
    input logic [7:0] width_i,tile_y_i,tile_x_i,
    input logic [4:0] channel_groups_i,channel_group_i,
    input logic rgb_i,
    output logic memory_read_o,
    output logic [13:0] memory_address_o,
    input logic [63:0] memory_data_i,
    input logic [3:0] position_i,
    input logic [1:0] kh_i,kw_i,
    output logic [63:0] activation_o
);
    typedef enum logic [1:0] {
        EMPTY,
        STREAM,
        DRAIN
    } state_t;

    state_t state;
    logic [63:0] halo[0:39];
    logic [5:0] req_idx, cap_idx;
    logic [1:0] halo_r;
    logic [3:0] halo_c;
    logic [7:0] width_q, y_q, x_q;
    logic [4:0] groups_q, group_q;
    logic [2:0] width_shift_q, group_shift_q;
    logic rgb_q, padding_q, cap_valid;

    logic signed [8:0] source_y, source_x;
    logic in_bounds, padding;
    logic [13:0] pixel_idx, word_idx;
    logic [1:0] row_l;
    logic [3:0] col_l;
    logic [5:0] lookup;

    function automatic logic [2:0] decode_width_shift(input logic [7:0] w);
        case (w)
            8'd128: decode_width_shift = 3'd7;
            8'd64:  decode_width_shift = 3'd6;
            8'd32:  decode_width_shift = 3'd5;
            8'd16:  decode_width_shift = 3'd4;
            8'd8:   decode_width_shift = 3'd3;
            8'd4:   decode_width_shift = 3'd2;
            default: decode_width_shift = 3'd0;
        endcase
    endfunction

    function automatic logic [2:0] decode_group_shift(input logic [4:0] g);
        case (g)
            5'd16: decode_group_shift = 3'd4;
            5'd8:  decode_group_shift = 3'd3;
            5'd4:  decode_group_shift = 3'd2;
            5'd2:  decode_group_shift = 3'd1;
            default: decode_group_shift = 3'd0;
        endcase
    endfunction

    always_comb begin
        source_y = $signed({1'b0, y_q}) + $signed({7'b0, halo_r}) - 9'sd1;
        source_x = $signed({1'b0, x_q}) + $signed({5'b0, halo_c}) - 9'sd1;
        in_bounds = (width_q != 0) && (groups_q != 0) && (group_q < groups_q) &&
                    !source_y[8] && !source_x[8] &&
                    (source_y[7:0] < width_q) && (source_x[7:0] < width_q);
        padding = !in_bounds;

        // Power-of-2 width and groups: pure bit-shift + OR (0 DSPs, 0 /10 or %10).
        pixel_idx = ({6'b0, source_y[7:0]} << width_shift_q) | {6'b0, source_x[7:0]};
        word_idx  = (pixel_idx << group_shift_q) | {9'b0, group_q};

        memory_read_o    = (state == STREAM) && !padding;
        memory_address_o = in_bounds ? word_idx : 14'd0;

        row_l = {1'b0, position_i[3]} + kh_i;
        col_l = {1'b0, position_i[2:0]} + {2'b0, kw_i};
        lookup = ({1'b0, row_l, 3'b0} + {3'b0, row_l, 1'b0}) + {2'b0, col_l};
        activation_o = (lookup < 6'd40) ? halo[lookup] : 64'd0;
        request_ready_o = (state == EMPTY);
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state         <= EMPTY;
            complete_o    <= 1'b0;
            req_idx       <= 6'd0;
            cap_idx       <= 6'd0;
            halo_r        <= 2'd0;
            halo_c        <= 4'd0;
            width_q       <= 8'd0;
            y_q           <= 8'd0;
            x_q           <= 8'd0;
            groups_q      <= 5'd0;
            group_q       <= 5'd0;
            width_shift_q <= 3'd0;
            group_shift_q <= 3'd0;
            rgb_q         <= 1'b0;
            padding_q     <= 1'b1;
            cap_valid     <= 1'b0;
        end else begin
            complete_o <= 1'b0;

            if (cap_valid) begin
                halo[cap_idx] <= padding_q ? 64'b0 : (rgb_q ? {40'b0, memory_data_i[23:0]} : memory_data_i);
            end

            case (state)
                EMPTY: begin
                    cap_valid <= 1'b0;
                    if (request_i) begin
                        width_q       <= width_i;
                        y_q           <= tile_y_i;
                        x_q           <= tile_x_i;
                        groups_q      <= channel_groups_i;
                        group_q       <= channel_group_i;
                        width_shift_q <= decode_width_shift(width_i);
                        group_shift_q <= decode_group_shift(channel_groups_i);
                        rgb_q         <= rgb_i;
                        req_idx       <= 6'd0;
                        halo_r        <= 2'd0;
                        halo_c        <= 4'd0;
                        state         <= STREAM;
                    end
                end
                STREAM: begin
                    padding_q <= padding;
                    cap_idx   <= req_idx;
                    cap_valid <= 1'b1;
                    if (req_idx == 6'd39) begin
                        state <= DRAIN;
                    end else begin
                        req_idx <= req_idx + 6'd1;
                        if (halo_c == 4'd9) begin
                            halo_c <= 4'd0;
                            halo_r <= halo_r + 2'd1;
                        end else begin
                            halo_c <= halo_c + 4'd1;
                        end
                    end
                end
                DRAIN: begin
                    cap_valid  <= 1'b0;
                    complete_o <= 1'b1;
                    state      <= EMPTY;
                end
                default: begin
                    cap_valid <= 1'b0;
                    state     <= EMPTY;
                end
            endcase
        end
    end
endmodule
