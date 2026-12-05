// Re-read the detected hand from full-resolution luma. Pool square crops
// from 84x84 through 224x224 into the existing 28x28 INT8 input format.
module hand_crop (
    input wire clk, rst_n, pixel_valid, start,
    input wire [16:0] pixel_index, input wire [7:0] luma,
    input wire [8:0] box_x0, box_x1, input wire [7:0] box_y0, box_y1,
    input wire [9:0] read_index,
    output reg done, output wire [7:0] normalized, intensity_range,
    output wire contrast_ok
);
    wire [8:0] width = box_x1-box_x0+9'd1;
    wire [8:0] height = {1'b0,box_y1}-{1'b0,box_y0}+9'd1;
    wire [8:0] longest = width>height ? width : height;
    wire [3:0] next_step = longest<=72 ? 4'd3 : longest<=100 ? 4'd4 :
                           longest<=128 ? 4'd5 : longest<=156 ? 4'd6 :
                           longest<=184 ? 4'd7 : 4'd8;
    wire [8:0] side = next_step*9'd28;
    wire [8:0] half_side = side>>1;
    wire [9:0] x_end_sum = {1'b0,box_x0}+{1'b0,box_x1}+10'd1;
    wire [8:0] y_end_sum = {1'b0,box_y0}+{1'b0,box_y1}+9'd1;
    wire [8:0] centered_x = x_end_sum[9:1]>half_side ? x_end_sum[9:1]-half_side : 9'd0;
    wire [8:0] centered_y = {1'b0,y_end_sum[8:1]}>half_side ? {1'b0,y_end_sum[8:1]}-half_side : 9'd0;
    wire [8:0] crop_x = centered_x>9'd320-side ? 9'd320-side : centered_x;
    wire [8:0] crop_y = centered_y>9'd240-side ? 9'd240-side : centered_y;
    wire [16:0] crop_start = crop_y*17'd320+{8'd0,crop_x};

    reg [3:0] step, within_x, within_y;
    reg [16:0] row_base, cell_base, cell_line, address;
    reg [4:0] cell_x;
    reg [9:0] issued_cells, written_cells;
    reg reading, read_valid, end_cell_d;
    wire end_x = within_x==step-1'b1;
    wire end_cell = end_x && within_y==step-1'b1;
    wire [16:0] next_row = row_base+step*17'd320;
    wire [16:0] next_cell = cell_x==27 ? next_row : cell_base+{13'd0,step};

    (* ram_style="block" *) reg [7:0] image[0:76799];
    reg [7:0] value;
    always @(posedge clk) begin
        if (pixel_valid) image[pixel_index] <= luma;
        if (reading) value <= image[address];
    end

    reg [13:0] total;
    wire [13:0] sum = total+{6'd0,value};
    reg [7:0] mean;
    always @* begin
        case (step)
            3: mean=sum/14'd9;
            4: mean=sum[11:4];
            5: mean=sum/14'd25;
            6: mean=sum/14'd36;
            7: mean=sum/14'd49;
            default: mean=sum[13:6];
        endcase
    end
    reg [7:0] samples[0:783];
    always @(posedge clk) if (read_valid && end_cell_d) samples[written_cells] <= mean;
    reg [7:0] lo, hi;
    reg [9:0] corners;
    always @(posedge clk) begin
        if (!rst_n) begin
            reading<=0; read_valid<=0; done<=0;
            lo<=255; hi<=0; corners<=0;
        end else begin
            done<=0;
            read_valid<=reading;
            end_cell_d<=end_cell;
            if (start) begin
                reading<=1; step<=next_step;
                within_x<=0; within_y<=0; cell_x<=0;
                row_base<=crop_start; cell_base<=crop_start; cell_line<=crop_start; address<=crop_start;
                issued_cells<=0; written_cells<=0;
                total<=0; lo<=255; hi<=0; corners<=0;
            end else begin
                if (reading) begin
                    within_x<=end_x ? 4'd0 : within_x+1'b1;
                    if (end_cell) begin
                        within_y<=0; cell_x<=cell_x==27 ? 5'd0 : cell_x+1'b1;
                        if (cell_x==27) row_base<=next_row;
                        cell_base<=next_cell; cell_line<=next_cell; address<=next_cell;
                        issued_cells<=issued_cells+1'b1;
                        if (issued_cells==783) reading<=0;
                    end else if (end_x) begin
                        within_y<=within_y+1'b1;
                        cell_line<=cell_line+17'd320; address<=cell_line+17'd320;
                    end else address<=address+1'b1;
                end
                if (read_valid) begin
                    total<=end_cell_d ? 14'd0 : sum;
                    if (end_cell_d) begin
                        if (mean<lo) lo<=mean;
                        if (mean>hi) hi<=mean;
                        if (written_cells==0 || written_cells==27 || written_cells==756 || written_cells==783)
                            corners<=corners+{2'd0,mean};
                        written_cells<=written_cells+1'b1;
                        if (written_cells==783) done<=1;
                    end
                end
            end
        end
    end
    assign intensity_range=hi-lo;
    assign contrast_ok=hi>=lo && intensity_range>=32;
    wire [8:0] endpoints = {1'b0,hi}+{1'b0,lo};
    wire light_background = corners>={endpoints,1'b0};
    wire [7:0] foreground = light_background ? hi-samples[read_index] : samples[read_index]-lo;
    wire [9:0] level = {foreground,2'b0};
    wire [9:0] three_ranges = intensity_range*10'd3;
    assign normalized = !contrast_ok ? 0 : level<=intensity_range ? 0 :
                        level<({2'b0,intensity_range}<<1) ? 42 :
                        level<three_ranges ? 85 : 127;
endmodule
