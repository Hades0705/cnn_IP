// Three-stage pipelined post-processor:
//   Stage 1: 32-bit bias addition (breaks psum mux -> 32x32 DSP multiply path)
//   Stage 2: 32x32 signed multiply (biased * multiplier)
//   Stage 3: symmetric round-half-up shift + saturation + ReLU
// Accepts 1 new sample every cycle.
module cnn_r4_postproc(
    input logic clk,rst_n,valid_i,
    input logic signed [31:0] accumulator_i,bias_i,
    input logic [31:0] multiplier_i,
    input logic [5:0] shift_i,
    output logic valid_o,
    output logic signed [31:0] biased_o,
    output logic signed [7:0] value_o
);
    logic s1_valid, s2_valid;
    logic signed [31:0] s1_biased, s2_biased;
    logic [31:0] s1_mult;
    logic [5:0] s1_shift, shift_q;
    logic signed [63:0] product_q;

    // Kept for simulation trace visibility; synthesis prunes negative-path logic
    // since ReLU clamps all negative values to 0.
    logic [64:0] magnitude, half, rounded;
    logic [64:0] pos_rounded;
    logic signed [7:0] saturated;
    logic signed [7:0] relu_out;

    always_comb begin
        half = (shift_q != 6'd0) ? (65'd1 << (shift_q - 6'd1)) : 65'd0;

        // Fast positive-only path for ReLU output (product_q[63]==1 always yields 0)
        pos_rounded = ({1'b0, product_q} + half) >> shift_q;
        if (product_q[63]) begin
            relu_out = 8'sd0;
        end else if (pos_rounded > 65'd127) begin
            relu_out = 8'sd127;
        end else begin
            relu_out = $signed(pos_rounded[7:0]);
        end

        // Full signed magnitude/rounded/saturated for trace/debug compatibility
        magnitude = product_q[63] ? {1'b0, (~product_q) + 64'd1} : {1'b0, product_q};
        rounded   = (magnitude + half) >> shift_q;
        if (product_q[63]) begin
            if (rounded >= 65'd128) saturated = -8'sd127 - 8'sd1;
            else                    saturated = -$signed(rounded[7:0]);
        end else if (rounded > 65'd127) begin
            saturated = 8'sd127;
        end else begin
            saturated = $signed(rounded[7:0]);
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            s1_valid  <= 1'b0;
            s2_valid  <= 1'b0;
            valid_o   <= 1'b0;
            s1_biased <= 32'sd0;
            s2_biased <= 32'sd0;
            biased_o  <= 32'sd0;
            s1_mult   <= 32'd0;
            s1_shift  <= 6'd0;
            shift_q   <= 6'd0;
            product_q <= 64'sd0;
            value_o   <= 8'sd0;
        end else begin
            s1_valid <= valid_i;
            s2_valid <= s1_valid;
            valid_o  <= s2_valid;

            if (valid_i) begin
                s1_biased <= $signed(accumulator_i) + $signed(bias_i); // exact 32-bit wrap
                s1_mult   <= multiplier_i;
                s1_shift  <= shift_i;
            end

            if (s1_valid) begin
                s2_biased <= s1_biased;
                product_q <= $signed(s1_biased) * $signed(s1_mult);
                shift_q   <= s1_shift;
            end

            if (s2_valid) begin
                biased_o <= s2_biased;
                value_o  <= relu_out;
            end
        end
    end
endmodule
