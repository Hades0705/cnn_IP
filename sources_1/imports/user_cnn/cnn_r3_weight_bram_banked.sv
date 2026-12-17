module cnn_r3_weight_bram_banked(
    input logic clk,
    input logic write_i,
    input logic [3:0] write_bank_i,
    input logic [11:0] write_address_i,
    input logic [63:0] write_data_i,
    input logic read_i,
    input logic [11:0] read_address_i,
    output wire [1023:0] read_data_o
);
    // Pure SDP BRAM template (no conditional reset on read_q) with external OOB gate.
    logic read_oob_q;
    wire [1023:0] raw_read_data;

    always_ff @(posedge clk) begin
        if (read_i) begin
            read_oob_q <= (read_address_i >= 12'd2349);
        end
    end

    for (genvar bank = 0; bank < 16; bank++) begin : g_bank
        (* ram_style = "block" *) logic [63:0] memory[0:2348];
        logic [63:0] read_q;
        always_ff @(posedge clk) begin
            if (write_i && (write_bank_i == bank) && (write_address_i < 12'd2349)) begin
                memory[write_address_i] <= write_data_i;
            end
            if (read_i) begin
                read_q <= memory[read_address_i];
            end
        end
        assign raw_read_data[bank*64+:64] = read_q;
    end

    assign read_data_o = read_oob_q ? 1024'd0 : raw_read_data;
endmodule
