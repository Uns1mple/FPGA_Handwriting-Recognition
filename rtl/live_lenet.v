module live_lenet(input wire clk,rst_n,start, input wire [7:0] image_byte,
    output reg [9:0] image_index, output reg busy,done, output reg [3:0] digit);
    // Set ap_start and auto_restart once. The core then waits for each next stream.
    reg awvalid,wvalid;
    wire awready,wready;
    always @(posedge clk) begin
        if (!rst_n) begin awvalid<=1; wvalid<=1; end
        else begin
            if (awready) awvalid<=0;
            if (wready) wvalid<=0;
        end
    end
    reg sending;
    wire ready, feature_valid, feature_ready, feature_last, score_valid, score_last;
    wire [7:0] feature;
    wire signed [7:0] score;
    reg signed [7:0] best;
    reg [3:0] cls, best_class;
    localparam [3:0] LAST_CLASS = 4'd5;
    wire wins=cls==0 || score>best;
    always @(posedge clk) begin
        if (!rst_n) begin sending<=0; image_index<=0; done<=0; busy<=0; cls<=0; digit<=0; best_class<=0; best<=0; end
        else begin
            done<=0;
            if (start && !busy) begin busy<=1; sending<=1; image_index<=0; cls<=0; end
            if (sending && ready) begin
                if (image_index==783) sending<=0;
                else image_index<=image_index+1'b1;
            end
            if (busy && score_valid) begin
                if (wins) begin best<=score; best_class<=cls; end
                if (score_last && cls==LAST_CLASS) begin digit<=wins ? cls : best_class; done<=1; busy<=0; end
                cls<=cls+1'b1;
            end
        end
    end
    conv1_axis conv(.aclk(clk),.aresetn(rst_n),.s_axis_tdata(image_byte),.s_axis_tvalid(sending),
        .s_axis_tready(ready),.s_axis_tlast(image_index==783),.s_axis_tkeep(1'b1),.m_axis_tdata(feature),
        .m_axis_tvalid(feature_valid),.m_axis_tready(feature_ready),.m_axis_tlast(feature_last),.m_axis_tkeep());
    lenet_tail tail(.ap_clk(clk),.ap_rst_n(rst_n),.in_axis_TDATA(feature),.in_axis_TVALID(feature_valid),
        .in_axis_TREADY(feature_ready),.in_axis_TKEEP(1'b1),.in_axis_TSTRB(1'b1),.in_axis_TLAST(feature_last),
        .out_axis_TDATA(score),.out_axis_TVALID(score_valid),.out_axis_TREADY(1'b1),.out_axis_TLAST(score_last),
        .s_axi_CTRL_AWVALID(awvalid),.s_axi_CTRL_AWREADY(awready),.s_axi_CTRL_AWADDR(4'd0),
        .s_axi_CTRL_WVALID(wvalid),.s_axi_CTRL_WREADY(wready),.s_axi_CTRL_WDATA(32'h81),.s_axi_CTRL_WSTRB(4'hf),
        .s_axi_CTRL_BREADY(1'b1),.s_axi_CTRL_ARVALID(1'b0),.s_axi_CTRL_ARADDR(4'd0),.s_axi_CTRL_RREADY(1'b1));
endmodule
