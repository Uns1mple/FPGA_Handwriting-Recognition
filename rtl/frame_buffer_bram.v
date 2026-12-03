`timescale 1ns/1ps

// 76800 x 8 RGB332 pixels, independent write/read clocks.
// The array is intentionally not reset: display is gated until initialization.
module frame_buffer_bram (
    input wire wr_clk,
    input wire wr_en,
    input wire [16:0] wr_addr,
    input wire [7:0] wr_data,
    input wire rd_clk,
    input wire rd_en,
    input wire [16:0] rd_addr,
    output reg [7:0] rd_data
);
    (* ram_style = "block" *) reg [7:0] memory [0:76799];
    always @(posedge wr_clk)
        if (wr_en) memory[wr_addr] <= wr_data;
    always @(posedge rd_clk)
        if (rd_en) rd_data <= memory[rd_addr];
endmodule
