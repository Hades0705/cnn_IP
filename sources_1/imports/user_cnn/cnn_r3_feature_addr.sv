module cnn_r3_feature_addr(
    input logic [7:0] width_i,y_i,x_i,
    input logic [4:0] groups_i,group_i,
    output logic [13:0] address_o,
    output logic in_range_o
);
    logic [2:0] w_shift, g_shift;
    logic [14:0] pixel_idx, word_idx;

    always_comb begin
        case (width_i)
            8'd128: w_shift = 3'd7;
            8'd64:  w_shift = 3'd6;
            8'd32:  w_shift = 3'd5;
            8'd16:  w_shift = 3'd4;
            8'd8:   w_shift = 3'd3;
            8'd4:   w_shift = 3'd2;
            default: w_shift = 3'd0;
        endcase
        case (groups_i)
            5'd16: g_shift = 3'd4;
            5'd8:  g_shift = 3'd3;
            5'd4:  g_shift = 3'd2;
            5'd2:  g_shift = 3'd1;
            default: g_shift = 3'd0;
        endcase

        pixel_idx  = ({7'b0, y_i} << w_shift) | {7'b0, x_i};
        word_idx   = (pixel_idx << g_shift) | {10'b0, group_i};
        in_range_o = (width_i != 0 && groups_i != 0 && y_i < width_i && x_i < width_i &&
                      group_i < groups_i && word_idx < 15'd16384);
        address_o  = in_range_o ? word_idx[13:0] : 14'b0;
    end
endmodule
