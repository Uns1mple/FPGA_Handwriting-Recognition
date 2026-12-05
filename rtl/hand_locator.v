// Find the largest supported skin-colour component in a 40x30 grid.
// Cells cover 8x8 camera pixels; the input stream belongs to a CRC-checked frame.
module hand_locator (
    input wire clk, rst_n, pixel_valid, frame_done,
    input wire [8:0] x, input wire [7:0] y,
    input wire [7:0] r, g, b,
    output reg done, output wire found,
    output wire [8:0] x0, x1, output wire [7:0] y0, y1
);
    localparam [2:0] CAPTURE=0, SCAN=1, POP=2, NEIGHBORS=3, EVALUATE=4;
    reg [2:0] state;
    wire [5:0] tile_x = x[8:3];
    wire [4:0] tile_y = y[7:3];
    wire [8:0] red = {1'b0,r}, green = {1'b0,g}, blue = {1'b0,b};
    wire skin = r>=45 && g>=24 && red>=green+9'd9 && red>=blue+9'd14 &&
                green+9'd12>=blue && red<=green+9'd95 && red<=blue+9'd145;
    reg [6:0] tile_count[0:39];
    wire tile_start = x[2:0]==0 && y[2:0]==0;
    wire tile_end = x[2:0]==7 && y[2:0]==7;
    wire [6:0] count = (tile_start ? 7'd0 : tile_count[tile_x]) + {6'd0,skin};

    reg [10:0] scan_index, head, tail;
    reg [5:0] scan_x;
    reg [4:0] scan_y;
    reg [10:0] current;
    reg [1:0] neighbor;
    wire [5:0] current_x = current[5:0];
    wire [4:0] current_y = current[10:6];
    reg [5:0] neighbor_x;
    reg [4:0] neighbor_y;
    reg inside_grid;
    always @* begin
        neighbor_x=current_x;
        neighbor_y=current_y;
        case (neighbor)
            0: begin neighbor_x=current_x-1'b1; inside_grid=current_x!=0; end
            1: begin neighbor_x=current_x+1'b1; inside_grid=current_x!=39; end
            2: begin neighbor_y=current_y-1'b1; inside_grid=current_y!=0; end
            default: begin neighbor_y=current_y+1'b1; inside_grid=current_y!=29; end
        endcase
    end

    (* ram_style="distributed" *) reg mask[0:1199];
    wire store_tile = state==CAPTURE && pixel_valid && tile_end;
    wire [10:0] tile_addr = tile_y*11'd40 + {5'd0,tile_x};
    wire [10:0] neighbor_addr = neighbor_y*11'd40 + {5'd0,neighbor_x};
    wire searching = (state==SCAN && scan_index<1200) || (state==NEIGHBORS && inside_grid);
    wire [10:0] search_addr = !searching ? 11'd0 : state==SCAN ? scan_index : neighbor_addr;
    wire enter = searching && mask[search_addr];
    always @(posedge clk) begin
        if (store_tile) mask[tile_addr] <= count>=12;
        else if (enter) mask[search_addr] <= 1'b0;
        if (state==CAPTURE && pixel_valid) tile_count[tile_x] <= count;
    end

    // Mark on insertion, so each cell can occupy the queue at most once.
    (* ram_style="block" *) reg [10:0] queue[0:1199];
    wire dequeue = state==POP && head!=tail;
    always @(posedge clk) begin
        if (enter) queue[state==SCAN ? 11'd0 : tail] <=
            state==SCAN ? {scan_y,scan_x} : {neighbor_y,neighbor_x};
        if (dequeue) current <= queue[head];
    end

    reg [5:0] min_x, max_x, best_min_x, best_max_x;
    reg [4:0] min_y, max_y, best_min_y, best_max_y;
    reg [10:0] best_count;
    wire [6:0] box_width = {1'b0,max_x}-{1'b0,min_x}+7'd1;
    wire [5:0] box_height = {1'b0,max_y}-{1'b0,min_y}+6'd1;
    assign found = best_count!=0;
    assign x0={best_min_x,3'b000};
    assign x1={best_max_x,3'b111};
    assign y0={best_min_y,3'b000};
    assign y1={best_max_y,3'b111};

    always @(posedge clk) begin
        if (!rst_n) begin
            state<=CAPTURE;
            done<=0;
            best_count<=0;
            best_min_x<=0; best_max_x<=0; best_min_y<=0; best_max_y<=0;
        end else begin
            done<=0;
            case (state)
                CAPTURE: if (frame_done) begin
                    scan_index<=0; scan_x<=0; scan_y<=0; best_count<=0;
                    state<=SCAN;
                end
                SCAN: if (scan_index==1200) begin
                    done<=1;
                    state<=CAPTURE;
                end else begin
                    scan_index<=scan_index+1'b1;
                    scan_x<=scan_x==39 ? 6'd0 : scan_x+1'b1;
                    if (scan_x==39) scan_y<=scan_y+1'b1;
                    if (enter) begin
                        min_x<=scan_x; max_x<=scan_x; min_y<=scan_y; max_y<=scan_y;
                        head<=0; tail<=1;
                        state<=POP;
                    end
                end
                POP: if (head==tail) state<=EVALUATE;
                     else begin
                         head<=head+1'b1; neighbor<=0; state<=NEIGHBORS;
                     end
                NEIGHBORS: begin
                    if (enter) begin
                        tail<=tail+1'b1;
                        if (neighbor_x<min_x) min_x<=neighbor_x;
                        if (neighbor_x>max_x) max_x<=neighbor_x;
                        if (neighbor_y<min_y) min_y<=neighbor_y;
                        if (neighbor_y>max_y) max_y<=neighbor_y;
                    end
                    if (neighbor==3) state<=POP;
                    neighbor<=neighbor+1'b1;
                end
                EVALUATE: begin
                    if (tail>=8 && tail>best_count && box_width>=2 && box_height>=3 &&
                        box_width<=28 && box_height<=28) begin
                        best_count<=tail;
                        best_min_x<=min_x; best_max_x<=max_x;
                        best_min_y<=min_y; best_max_y<=max_y;
                    end
                    state<=SCAN;
                end
                default: state<=CAPTURE;
            endcase
        end
    end
endmodule
