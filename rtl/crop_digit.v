// QVGA RGB565 -> mean intensity of each 4x4 cell in a centered 112x112 crop.
module crop_digit(input wire clk, rst_n, wr_en, input wire [16:0] wr_addr,
    input wire [15:0] rgb, input wire [9:0] read_index, output wire [7:0] normalized,
    output wire contrast_ok, output wire [7:0] intensity_range);
    reg [8:0] next_x;
    reg [7:0] next_y;
    wire [8:0] x = wr_addr == 0 ? 0 : next_x;
    wire [7:0] y = wr_addr == 0 ? 0 : next_y;
    wire inside_roi = x>=104 && x<216 && y>=64 && y<176;
    wire [4:0] col = (x-104)>>2;
    wire [4:0] row = (y-64)>>2;
    wire [9:0] index = row*28+col;
    wire [7:0] red={rgb[15:11],rgb[15:13]}, green={rgb[10:5],rgb[10:9]}, blue={rgb[4:0],rgb[4:2]};
    wire [9:0] luminance_sum = {2'b0,red}+{1'b0,green,1'b0}+{2'b0,blue};
    reg [11:0] block_sum[0:27];
    wire [11:0] sum = (x[1:0]==0 && y[1:0]==0 ? 12'd0 : block_sum[col])+luminance_sum[9:2];
    wire [7:0] mean = sum[11:4];
    reg [7:0] samples[0:783];
    reg [7:0] lo, hi;
    reg [9:0] corners;
    always @(posedge clk) begin
        if (!rst_n) begin next_x<=0; next_y<=0; lo<=255; hi<=0; corners<=0; end
        else if (wr_en) begin
            next_x <= x==319 ? 0 : x+1'b1;
            next_y <= x==319 ? y+1'b1 : y;
            if (wr_addr==0) begin lo<=255; hi<=0; corners<=0; end
            if (inside_roi) begin
                block_sum[col]<=sum;
                if (x[1:0]==3 && y[1:0]==3) begin
                    samples[index]<=mean;
                    if (mean<lo) lo<=mean;
                    if (mean>hi) hi<=mean;
                    if ((col==0 || col==27) && (row==0 || row==27)) corners<=corners+mean;
                end
            end
        end
    end
    assign intensity_range=hi-lo;
    assign contrast_ok=hi>=lo && intensity_range>=32;
    wire [8:0] endpoints = {1'b0,hi}+{1'b0,lo};
    wire light_background = corners>={endpoints,1'b0};
    wire [7:0] foreground=light_background ? hi-samples[read_index] : samples[read_index]-lo;
    // Four-level antialiasing, saturating faint background and strong foreground.
    wire [9:0] level = {foreground,2'b0};
    wire [9:0] three_ranges = intensity_range*3;
    assign normalized = !contrast_ok ? 0 : level<=intensity_range ? 0 :
                        level<({2'b0,intensity_range}<<1) ? 42 :
                        level<three_ranges ? 85 : 127;
endmodule
