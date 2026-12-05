`timescale 1ns/1ps
module lcd_top (
    input wire sys_clk, sys_rst_n, esp_uart_rx,
    input wire esp_spi_miso, esp_spi_ready,
    output wire esp_spi_sclk, esp_spi_cs_n, esp_spi_mosi,
    output wire [1:0] uart_led,
    output wire lcd_clk, lcd_de,
    inout wire [23:0] lcd_rgb,
    output wire lcd_bl, lcd_rst, lcd_hs, lcd_vs
);
    wire lcd_pclk;
    reg lcd_div2;
    always @(posedge sys_clk or negedge sys_rst_n)
        if (!sys_rst_n) lcd_div2<=0; else lcd_div2<=~lcd_div2;
    BUFG u_pixel_clock (.I(lcd_div2),.O(lcd_pclk));
    (* ASYNC_REG="TRUE" *) reg uart_reset_meta, uart_reset_n;
    (* ASYNC_REG="TRUE" *) reg pixel_reset_meta, pixel_reset_n;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin uart_reset_meta<=0; uart_reset_n<=0; end
        else begin uart_reset_meta<=1; uart_reset_n<=uart_reset_meta; end
    end
    always @(posedge lcd_pclk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin pixel_reset_meta<=0; pixel_reset_n<=0; end
        else begin pixel_reset_meta<=1; pixel_reset_n<=pixel_reset_meta; end
    end
    wire [23:0] lcd_rgb_i, lcd_rgb_o, pixel_data;
    wire lcd_de_scan;
    wire [15:0] lcd_id;
    assign lcd_de=pixel_reset_n && lcd_de_scan;
    genvar i;
    generate for (i=0;i<24;i=i+1) begin: IOBUF_RGB
        IOBUF #(.DRIVE(12),.IBUF_LOW_PWR("TRUE"),.IOSTANDARD("DEFAULT"),.SLEW("SLOW"))
            IOBUF_inst (.O(lcd_rgb_i[i]),.IO(lcd_rgb[i]),.I(lcd_rgb_o[i]),.T(~lcd_de));
    end endgenerate
    rd_id u_rd_id (.clk(sys_clk),.rst_n(sys_rst_n),.lcd_rgb(lcd_rgb_i),.lcd_id(lcd_id));
    wire pixel_req, frame_start;
    wire [9:0] pixel_xpos, output_xpos;
    wire [8:0] pixel_ypos, output_ypos;
    lcd_driver u_lcd_driver (
        .lcd_pclk(lcd_pclk),.rst_n(pixel_reset_n),.pixel_data(pixel_data),
        .pixel_req(pixel_req),.pixel_xpos(pixel_xpos),.pixel_ypos(pixel_ypos),
        .frame_start(frame_start),.output_xpos(output_xpos),.output_ypos(output_ypos),
        .lcd_clk(lcd_clk),.lcd_de(lcd_de_scan),.lcd_rgb(lcd_rgb_o),
        .lcd_bl(lcd_bl),.lcd_rst(lcd_rst),.lcd_hs(lcd_hs),.lcd_vs(lcd_vs));

    wire [7:0] uart_data;
    wire uart_valid, uart_framing_error, packet_valid, packet_error, sequence_error;
    wire [31:0] last_sequence, packet_count, bad_packet_count, gap_count, restart_count;
    uart_rx u_uart_rx (.clk(sys_clk),.rst_n(uart_reset_n),.rx(esp_uart_rx),
        .rx_data(uart_data),.rx_valid(uart_valid),.framing_error(uart_framing_error));
    uart_test_parser u_uart_test_parser (.clk(sys_clk),.rst_n(uart_reset_n),
        .rx_data(uart_data),.rx_valid(uart_valid),.framing_error(uart_framing_error),
        .packet_valid(packet_valid),.packet_error(packet_error),.sequence_error(sequence_error),
        .last_sequence(last_sequence),.packet_count(packet_count),.bad_packet_count(bad_packet_count),
        .gap_count(gap_count),.restart_count(restart_count));

    wire [7:0] spi_byte_data;
    wire spi_byte_valid, spi_start, spi_done, spi_abort, spi_timeout;
    wire spi_ready_sync, spi_busy, spi_debug_ready_meta, spi_ready_dip_pulse, spi_ready_start_qualified;
    wire [31:0] spi_timeout_count, spi_abort_count, spi_ready_dip_count;
    wire [2:0] spi_debug_state, spi_debug_abort_state;
    wire [15:0] spi_debug_sampled_bits, spi_debug_abort_bits, spi_debug_ready_dip_bits;
    wire swap_pending, write_bank, display_bank, display_valid;
    wire capture_frame_done, frame_active, inference_busy, inference_done, contrast_ok;
    wire [3:0] predicted_digit;
    wire [7:0] roi_range;
    wire [9:0] cnn_index;
    wire [7:0] cnn_byte;
    reg [4:0] result_bank0, result_bank1;
    reg [34:0] box_bank0, box_bank1;
    reg processing_frame;
    wire [5:0] next_chunk;
    wire [31:0] completed_frame_id, swap_count, displayed_frame_id;
    spi_master_rx #(.HALF_CLKS(8),.PACKET_BYTES(2592)) u_spi_master (
        .clk(sys_clk),.rst_n(uart_reset_n),.allow_start(!swap_pending && !capture_frame_done && !processing_frame),
        .ready_async(esp_spi_ready),.miso(esp_spi_miso),
        .sclk(esp_spi_sclk),.cs_n(esp_spi_cs_n),.mosi(esp_spi_mosi),
        .ready_sync(spi_ready_sync),.busy(spi_busy),.byte_data(spi_byte_data),.byte_valid(spi_byte_valid),
        .transfer_start(spi_start),.transfer_done(spi_done),.transfer_abort(spi_abort),
        .timeout_pulse(spi_timeout),.timeout_count(spi_timeout_count),.abort_count(spi_abort_count),
        .debug_state(spi_debug_state),.debug_ready_meta(spi_debug_ready_meta),
        .debug_sampled_bits(spi_debug_sampled_bits),.debug_abort_bits(spi_debug_abort_bits),
        .debug_abort_state(spi_debug_abort_state),.ready_dip_count(spi_ready_dip_count),
        .debug_ready_dip_bits(spi_debug_ready_dip_bits),.ready_dip_pulse(spi_ready_dip_pulse),
        .ready_start_qualified(spi_ready_start_qualified));
    wire wr_en;
    wire [16:0] wr_addr, rd_addr;
    wire [15:0] wr_data;
    wire [7:0] rd_data0, rd_data1;
    wire [7:0] preview_write={wr_data[15:13],wr_data[10:8],wr_data[4:3]};
    wire image_packet_valid, image_packet_error;
    wire [31:0] image_good_count, image_bad_count, payload_crc_error_count;
    wire [31:0] header_error_count, order_error_count, frame_count, frame_drop_count, frame_timeout_count;
    wire [3:0] last_error_flags;
    wire [31:0] last_error_frame_id, last_error_calculated_crc, last_error_received_crc;
    wire [31:0] last_error_header_crc, last_error_calculated_header_crc;
    wire [15:0] last_error_chunk, last_error_sampled_bits, last_error_ready_dip_bits;
    wire [11:0] last_error_byte_count;
    wire last_error_ready_dipped;
    image_packet_parser u_image_parser (
        .clk(sys_clk),.rst_n(uart_reset_n),.transfer_start(spi_start),.transfer_done(spi_done),
        .transfer_abort(spi_abort),.transport_timeout(spi_timeout),
        .byte_valid(spi_byte_valid),.byte_data(spi_byte_data),
        .ready_dip_pulse(spi_ready_dip_pulse),.ready_dip_bits(spi_debug_ready_dip_bits),
        .sampled_bits(spi_debug_sampled_bits),.wr_en(wr_en),.wr_addr(wr_addr),.wr_data(wr_data),
        .packet_valid(image_packet_valid),.packet_error(image_packet_error),
        .frame_complete(capture_frame_done),.frame_active(frame_active),.next_chunk(next_chunk),
        .completed_frame_id(completed_frame_id),.good_count(image_good_count),.bad_count(image_bad_count),
        .payload_crc_error_count(payload_crc_error_count),.header_error_count(header_error_count),
        .order_error_count(order_error_count),.frame_count(frame_count),.frame_drop_count(frame_drop_count),
        .frame_timeout_count(frame_timeout_count),.last_error_flags(last_error_flags),
        .last_error_frame_id(last_error_frame_id),.last_error_chunk(last_error_chunk),
        .last_error_calculated_crc(last_error_calculated_crc),.last_error_received_crc(last_error_received_crc),
        .last_error_header_crc(last_error_header_crc),.last_error_calculated_header_crc(last_error_calculated_header_crc),
        .last_error_sampled_bits(last_error_sampled_bits),.last_error_byte_count(last_error_byte_count),
        .last_error_ready_dipped(last_error_ready_dipped),.last_error_ready_dip_bits(last_error_ready_dip_bits));
    // Pixel writes are speculative until the parser confirms the complete frame.
    reg [8:0] next_x;
    reg [7:0] next_y;
    wire [8:0] camera_x = wr_addr==0 ? 9'd0 : next_x;
    wire [7:0] camera_y = wr_addr==0 ? 8'd0 : next_y;
    always @(posedge sys_clk) if (wr_en) begin
        next_x<=camera_x==319 ? 9'd0 : camera_x+1'b1;
        next_y<=camera_x==319 ? camera_y+1'b1 : camera_y;
    end
    wire [7:0] red={wr_data[15:11],wr_data[15:13]};
    wire [7:0] green={wr_data[10:5],wr_data[10:9]};
    wire [7:0] blue={wr_data[4:0],wr_data[4:2]};
    wire [9:0] luma_sum={2'b0,red}+{1'b0,green,1'b0}+{2'b0,blue};
    wire location_done, hand_found, crop_done;
    wire [8:0] hand_x0, hand_x1;
    wire [7:0] hand_y0, hand_y1;
    hand_locator locate(.clk(sys_clk),.rst_n(uart_reset_n),.pixel_valid(wr_en),.frame_done(capture_frame_done),
        .x(camera_x),.y(camera_y),.r(red),.g(green),.b(blue),
        .done(location_done),.found(hand_found),.x0(hand_x0),.x1(hand_x1),.y0(hand_y0),.y1(hand_y1));
    hand_crop crop(.clk(sys_clk),.rst_n(uart_reset_n),.pixel_valid(wr_en),.pixel_index(wr_addr),
        .luma(luma_sum[9:2]),.start(location_done && hand_found),
        .box_x0(hand_x0),.box_x1(hand_x1),.box_y0(hand_y0),.box_y1(hand_y1),
        .read_index(cnn_index),.normalized(cnn_byte),.contrast_ok(contrast_ok),
        .intensity_range(roi_range),.done(crop_done));
    live_lenet network(.clk(sys_clk),.rst_n(uart_reset_n),.start(crop_done && contrast_ok),.image_byte(cnn_byte),
        .image_index(cnn_index),.busy(inference_busy),.done(inference_done),.digit(predicted_digit));

    // The bank crosses clock domains unchanged until the LCD acknowledges it.
    wire frame_ready_to_present = inference_done || (location_done && !hand_found) ||
                                  (crop_done && !contrast_ok);
    always @(posedge sys_clk) begin
        if (!uart_reset_n) processing_frame<=0;
        else if (capture_frame_done) processing_frame<=1;
        else if (frame_ready_to_present) processing_frame<=0;
        if (frame_ready_to_present) begin
            if (write_bank) begin
                box_bank1<={hand_found,hand_x0,hand_x1,hand_y0,hand_y1};
                result_bank1<={inference_done,inference_done ? predicted_digit : 4'd0};
            end else begin
                box_bank0<={hand_found,hand_x0,hand_x1,hand_y0,hand_y1};
                result_bank0<={inference_done,inference_done ? predicted_digit : 4'd0};
            end
        end
    end
    frame_exchange u_frame_exchange (.sys_clk(sys_clk),.sys_rst_n(uart_reset_n),
        .frame_complete(frame_ready_to_present),.completed_frame_id(completed_frame_id),
        .write_bank(write_bank),.swap_pending(swap_pending),.swap_count(swap_count),.displayed_frame_id(displayed_frame_id),
        .pixel_clk(lcd_pclk),.pixel_rst_n(pixel_reset_n),.frame_start(frame_start),
        .display_bank(display_bank),.display_valid(display_valid));
    wire rd_en, image_ready;
    frame_buffer_bram u_frame_buffer0 (.wr_clk(sys_clk),.wr_en(wr_en && !swap_pending && !write_bank),
        .wr_addr(wr_addr),.wr_data(preview_write),.rd_clk(lcd_pclk),.rd_en(rd_en && !display_bank),.rd_addr(rd_addr),.rd_data(rd_data0));
    frame_buffer_bram u_frame_buffer1 (.wr_clk(sys_clk),.wr_en(wr_en && !swap_pending && write_bank),
        .wr_addr(wr_addr),.wr_data(preview_write),.rd_clk(lcd_pclk),.rd_en(rd_en && display_bank),.rd_addr(rd_addr),.rd_data(rd_data1));
    assign image_ready=display_valid;
    split_view view(.clk(lcd_pclk),.rst_n(pixel_reset_n),.req(pixel_req),.valid(display_valid),
        .x(pixel_xpos),.y(pixel_ypos),.preview(display_bank ? rd_data1 : rd_data0),
        .prediction(display_bank ? result_bank1 : result_bank0),.hand_box(display_bank ? box_bank1 : box_bank0),
        .read_en(rd_en),.read_addr(rd_addr),.color(pixel_data));
    (* ASYNC_REG="TRUE" *) reg image_ready_meta, image_ready_sync;
    (* ASYNC_REG="TRUE" *) reg display_bank_meta, display_bank_sync;
    always @(posedge sys_clk or negedge uart_reset_n) begin
        if (!uart_reset_n) begin image_ready_meta<=0; image_ready_sync<=0; display_bank_meta<=0; display_bank_sync<=0; end
        else begin image_ready_meta<=image_ready; image_ready_sync<=image_ready_meta;
            display_bank_meta<=display_bank; display_bank_sync<=display_bank_meta; end
    end
    reg activity_state, error_sticky;
    always @(posedge sys_clk or negedge uart_reset_n) begin
        if (!uart_reset_n) begin activity_state<=0; error_sticky<=0; end
        else begin
            if (capture_frame_done) activity_state<=~activity_state;
            if (image_packet_error || spi_abort || spi_timeout || packet_error || sequence_error) error_sticky<=1;
        end
    end
    assign uart_led={error_sticky,activity_state};
    wire [34:0] current_debug_box = display_bank_sync ? box_bank1 : box_bank0;
    (* KEEP="TRUE" *) reg [9:0] displayed_hand_position;
    always @(posedge sys_clk) begin
        if (!uart_reset_n || !image_ready_sync) displayed_hand_position<=0;
        else displayed_hand_position<={current_debug_box[34],current_debug_box[33:29],current_debug_box[15:12]};
    end
    ila_uart u_ila_uart (.clk(sys_clk),
        .probe0(uart_valid),.probe1(packet_count),.probe2(bad_packet_count),.probe3(lcd_id),
        .probe4(image_ready_sync),.probe5(spi_ready_sync),.probe6(spi_busy),
        .probe7(spi_byte_valid),.probe8(spi_byte_data),.probe9(image_packet_valid),.probe10(image_packet_error),
        .probe11(image_good_count),.probe12(image_bad_count),.probe13(payload_crc_error_count),
        .probe14(header_error_count),.probe15(order_error_count),.probe16(capture_frame_done),
        .probe17(completed_frame_id),.probe18(frame_count),.probe19(frame_drop_count),
        .probe20(next_chunk),.probe21(frame_active),.probe22(swap_pending),.probe23(swap_count),
        .probe24(write_bank),.probe25(display_bank_sync),.probe26(spi_timeout_count),
        .probe27(spi_abort_count),.probe28(spi_ready_dip_count),.probe29(spi_debug_ready_dip_bits),
        .probe30(last_error_flags),.probe31(last_error_frame_id),.probe32(last_error_chunk),
        .probe33(last_error_calculated_crc),.probe34({displayed_hand_position,1'b0,roi_range,display_bank_sync ? result_bank1 : result_bank0,4'd0,predicted_digit}),
        .probe35(last_error_header_crc),.probe36(last_error_calculated_header_crc),
        .probe37(spi_debug_sampled_bits),.probe38(wr_addr),.probe39(wr_en),
        .probe40(frame_timeout_count),.probe41(last_error_ready_dipped),.probe42(last_error_ready_dip_bits),
        .probe43(last_error_sampled_bits),.probe44(esp_spi_cs_n),.probe45(esp_spi_sclk),.probe46(last_error_byte_count));
endmodule
