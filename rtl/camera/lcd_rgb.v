`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/08/17 15:27:43
// Design Name: 
// Module Name: lcd_rgb
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module rd_id(
    input clk,
    input rst_n,
    input [23:0] lcd_rgb, //RGB LCD 像素数据,用于读取 ID
    output reg [15:0]lcd_id  //LCD 屏 ID

    );

reg rd_flag; //读 ID 标志

//获取 LCD IDM2:B7 M1:G7 M0:R7
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        rd_flag <= 1'b0;
        lcd_id <= 16'd0;
    end
    else begin
        if(rd_flag == 1'b0) begin
            rd_flag <= 1'b1;
            case ({lcd_rgb[7],lcd_rgb[15],lcd_rgb[23]})
                3'b000:     lcd_id <= 16'h4342;
                3'b001:     lcd_id <= 16'h7084;
                3'b010:     lcd_id <= 16'h7016;
                3'b100:     lcd_id <= 16'h4384;
                3'b101:     lcd_id <= 16'h1018;
                default:    lcd_id <= 16'd0;
            endcase
        end
    end
end
endmodule
