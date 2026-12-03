// Input 28x28 raster, output pixel-major 28x28x6. Padding is generated locally.
module conv1_axis(
    (* X_INTERFACE_PARAMETER="ASSOCIATED_BUSIF s_axis:m_axis, ASSOCIATED_RESET aresetn" *)
    input wire aclk, input wire aresetn,
    (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 s_axis TDATA" *) input wire [7:0] s_axis_tdata, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 s_axis TVALID" *) input wire s_axis_tvalid, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 s_axis TREADY" *) output wire s_axis_tready,
    (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 s_axis TLAST" *) input wire s_axis_tlast, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 s_axis TKEEP" *) input wire s_axis_tkeep,
    (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 m_axis TDATA" *) output wire [7:0] m_axis_tdata, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 m_axis TVALID" *) output wire m_axis_tvalid, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 m_axis TREADY" *) input wire m_axis_tready,
    (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 m_axis TLAST" *) output wire m_axis_tlast, (* X_INTERFACE_INFO="xilinx.com:interface:axis:1.0 m_axis TKEEP" *) output wire m_axis_tkeep
);
    `include "conv1_quant.vh"
    `include "conv1_rom.vh"
    reg [4:0] x, y;
    reg emitting, last_window;
    reg [2:0] channel;
    wire interior = x >= 2 && x < 30 && y >= 2 && y < 30;
    assign s_axis_tready = aresetn && !emitting && interior;
    wire step_window = !emitting && (!interior || (s_axis_tvalid && s_axis_tready));
    wire signed [7:0] pixel = interior ? s_axis_tdata : 8'd0;

    // Each delay is exactly 32 accepted padded samples. Initial rows are discarded.
    reg signed [7:0] line1 [0:31], line2 [0:31], line3 [0:31], line4 [0:31];
    reg signed [7:0] window [0:24];
    integer r, c;
    always @(posedge aclk) if (aresetn && step_window) begin
        line1[x] <= pixel;
        line2[x] <= line1[x];
        line3[x] <= line2[x];
        line4[x] <= line3[x];
        for (r=0; r<5; r=r+1)
            for (c=0; c<4; c=c+1) window[r*5+c] <= window[r*5+c+1];
        window[4] <= line4[x];
        window[9] <= line3[x];
        window[14] <= line2[x];
        window[19] <= line1[x];
        window[24] <= pixel;
    end

    wire advance = !m_axis_tvalid || m_axis_tready;
    always @(posedge aclk) begin
        if (!aresetn) begin
            x <= 0; y <= 0; emitting <= 0; channel <= 0; last_window <= 0;
        end else if (step_window) begin
            x <= x + 1'b1;
            if (x == 31) y <= y + 1'b1;
            if (x >= 4 && y >= 4) begin
                emitting <= 1;
                channel <= 0;
                last_window <= x == 31 && y == 31;
            end
        end else if (emitting && advance) begin
            if (channel == 5) emitting <= 0;
            else channel <= channel + 1'b1;
        end
    end

    // Stage 0 products, stages 1..5 balanced reductions, stage 6 requantization.
    reg [6:0] valid_pipe, last_pipe;
    reg [2:0] tags [0:4];
    reg signed [15:0] products [0:24];
    reg signed [16:0] sum1 [0:12];
    reg signed [17:0] sum2 [0:6];
    reg signed [18:0] sum3 [0:3];
    reg signed [19:0] sum4 [0:1];
    reg signed [31:0] acc;
    reg [7:0] result;
    localparam signed [15:0] MULTIPLIER = `CONV1_MULT;
    wire signed [47:0] scaled = acc * MULTIPLIER;
    wire signed [47:0] shifted = (scaled + (48'sd1 <<< (`CONV1_SHIFT-1))) >>> `CONV1_SHIFT;
    integer i;
    always @(posedge aclk) begin
        if (!aresetn) begin
            valid_pipe <= 0;
            last_pipe <= 0;
        end else if (advance) begin
            valid_pipe <= {valid_pipe[5:0], emitting};
            last_pipe <= {last_pipe[5:0], emitting && last_window && channel == 5};
            tags[0] <= channel;
            for (i=1; i<5; i=i+1) tags[i] <= tags[i-1];
            for (i=0; i<25; i=i+1) products[i] <= window[i] * kernel_weight(channel*25+i);
            for (i=0; i<12; i=i+1) sum1[i] <= products[2*i] + products[2*i+1];
            sum1[12] <= products[24];
            for (i=0; i<6; i=i+1) sum2[i] <= sum1[2*i] + sum1[2*i+1];
            sum2[6] <= sum1[12];
            for (i=0; i<3; i=i+1) sum3[i] <= sum2[2*i] + sum2[2*i+1];
            sum3[3] <= sum2[6];
            for (i=0; i<2; i=i+1) sum4[i] <= sum3[2*i] + sum3[2*i+1];
            acc <= sum4[0] + sum4[1] + kernel_bias(tags[4]);
            if (shifted <= 0) result <= 0;
            else if (shifted > 127) result <= 127;
            else result <= shifted[7:0];
        end
    end
    assign m_axis_tdata = result;
    assign m_axis_tvalid = valid_pipe[6];
    assign m_axis_tlast = last_pipe[6];
    assign m_axis_tkeep = 1'b1;
endmodule
