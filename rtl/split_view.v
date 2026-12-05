module split_view(input wire clk, rst_n, req, valid, input wire [9:0] x,
    input wire [8:0] y, input wire [7:0] preview, input wire [4:0] prediction,
    input wire [34:0] hand_box,
    output wire read_en, output wire [16:0] read_addr, output wire [23:0] color);
    wire camera=x>=40 && x<360 && y>=120 && y<360;
    wire [8:0] sx=x-40;
    wire [7:0] sy=y-120;
    assign read_en=req && valid && camera;
    assign read_addr=read_en ? sy*320+sx : 0;
    wire [8:0] box_x0=hand_box[33:25], box_x1=hand_box[24:16];
    wire [7:0] box_y0=hand_box[15:8], box_y1=hand_box[7:0];
    wire in_box=hand_box[34] && sx>=box_x0 && sx<=box_x1 && sy>=box_y0 && sy<=box_y1;
    wire roi_outline=in_box && (sx<=box_x0+9'd1 || sx>=box_x1-9'd1 ||
                                sy<=box_y0+8'd1 || sy>=box_y1-8'd1);
    wire left=x<400;
    wire [9:0] tx=left ? x-128 : x-540;
    wire [8:0] ty=y-62;
    reg [35:0] title_line;
    always @* begin
        case ({!left,ty[4:2]})
            4'd0: title_line = 36'b011100011100100010111110111100011100;
            4'd1: title_line = 36'b100010100010110110100000100010100010;
            4'd2: title_line = 36'b100000100010101010100000100010100010;
            4'd3: title_line = 36'b100000111110101010111100111100111110;
            4'd4: title_line = 36'b100000100010100010100000101000100010;
            4'd5: title_line = 36'b100010100010100010100000100100100010;
            4'd6: title_line = 36'b011100100010100010111110100010100010;
            4'd8: title_line = 36'b111100111110011100111110111110000000;
            4'd9: title_line = 36'b100010001000100010001000001000000000;
            4'd10: title_line = 36'b100010001000100000001000001000000000;
            4'd11: title_line = 36'b100010001000101110001000001000000000;
            4'd12: title_line = 36'b100010001000100010001000001000000000;
            4'd13: title_line = 36'b100010001000100010001000001000000000;
            4'd14: title_line = 36'b111100111110011110111110001000000000;
            default: title_line=0;
        endcase
    end
    wire title=ty<28 && tx<144 && title_line[35-tx[7:2]];
    reg [6:0] segments;
    always @* begin
        case (prediction[3:0])
            0:segments=7'b1111110; 1:segments=7'b0110000; 2:segments=7'b1101101;
            3:segments=7'b1111001; 4:segments=7'b0110011; 5:segments=7'b1011011;
            6:segments=7'b1011111; 7:segments=7'b1110000; 8:segments=7'b1111111;
            default:segments=7'b1111011;
        endcase
        if (!valid || !prediction[4]) segments=7'b0000001;
    end
    wire horizontal=x>=555 && x<645;
    wire upper=y>=148 && y<230, lower=y>=250 && y<332;
    wire lbar=x>=535 && x<555, rbar=x>=645 && x<665;
    wire lit=(segments[6] && horizontal && y>=128 && y<148) ||
             (segments[5] && rbar && upper) || (segments[4] && rbar && lower) ||
             (segments[3] && horizontal && y>=332 && y<352) ||
             (segments[2] && lbar && lower) || (segments[1] && lbar && upper) ||
             (segments[0] && horizontal && y>=230 && y<250);
    reg camera_d, overlay_d;
    reg [23:0] fill;
    always @(posedge clk) begin
        camera_d<=rst_n && read_en;
        overlay_d<=camera && roi_outline;
        if (title) fill<=24'hdde8ed;
        else if (x==399 || x==400) fill<=24'h536776;
        else if (lit) fill<=valid && prediction[4] ? 24'h56e8a7 : 24'h81939a;
        else fill<=left ? 24'h172731 : 24'h102029;
    end
    wire [7:0] red={preview[7:5],preview[7:5],preview[7:6]};
    wire [7:0] green={preview[4:2],preview[4:2],preview[4:3]};
    wire [7:0] blue={4{preview[1:0]}};
    assign color=camera_d ? (overlay_d ? 24'hffbe4a : {red,green,blue}) : fill;
endmodule
