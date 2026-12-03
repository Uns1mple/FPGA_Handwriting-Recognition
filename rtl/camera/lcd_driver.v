`timescale 1ns/1ps

// This stage supports the confirmed 800x480 DE-mode LCD only.
// A one-clock request lead matches the synchronous BRAM read latency.
module lcd_driver (
    input wire lcd_pclk,
    input wire rst_n,
    input wire [23:0] pixel_data,
    output wire pixel_req,
    output wire [9:0] pixel_xpos,
    output wire [8:0] pixel_ypos,
    output wire frame_start,
    output reg [9:0] output_xpos,
    output reg [8:0] output_ypos,
    output wire lcd_clk,
    output reg lcd_de,
    output wire [23:0] lcd_rgb,
    output wire lcd_bl, lcd_rst, lcd_hs, lcd_vs
);
    localparam integer H_TOTAL=1056, V_TOTAL=525;
    localparam integer H_START=216, V_START=35;
    reg [10:0] cnt_h;
    reg [9:0] cnt_v;
    reg scan_enabled;
    assign pixel_req = scan_enabled && cnt_h >= H_START-1 &&
                       cnt_h < H_START-1+800 &&
                       cnt_v >= V_START && cnt_v < V_START+480;
    assign pixel_xpos = pixel_req ? cnt_h-(H_START-1) : 10'd0;
    assign pixel_ypos = pixel_req ? cnt_v-V_START : 9'd0;
    assign frame_start = scan_enabled && cnt_h==0 && cnt_v==0;
    assign lcd_clk = lcd_pclk;
    assign lcd_rgb = lcd_de ? pixel_data : 24'd0;
    assign lcd_bl=1'b1;
    assign lcd_rst=1'b1;
    assign lcd_hs=1'b1;
    assign lcd_vs=1'b1;

    always @(posedge lcd_pclk) begin
        if (!rst_n) begin
            cnt_h <= 0;
            cnt_v <= 0;
            lcd_de <= 0;
            output_xpos <= 0;
            output_ypos <= 0;
            scan_enabled <= 0;
        end else begin
            scan_enabled <= 1;
            if (cnt_h == H_TOTAL-1) begin
                cnt_h <= 0;
                if (cnt_v == V_TOTAL-1) cnt_v <= 0;
                else cnt_v <= cnt_v+1'b1;
            end else cnt_h <= cnt_h+1'b1;
            lcd_de <= pixel_req;
            output_xpos <= pixel_xpos;
            output_ypos <= pixel_ypos;
        end
    end
endmodule
