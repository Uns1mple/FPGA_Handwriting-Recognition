`timescale 1ns/1ps

// A submitted bank remains immutable until the pixel-domain frame boundary ACK.
// Both domains share the board reset; a standalone ESP32 reset preserves the old image.
module frame_exchange (
    input wire sys_clk, sys_rst_n, frame_complete,
    input wire [31:0] completed_frame_id,
    output reg write_bank, swap_pending,
    output reg [31:0] swap_count, displayed_frame_id,
    input wire pixel_clk, pixel_rst_n, frame_start,
    output reg display_bank, display_valid
);
    reg req_toggle, ack_toggle;
    reg [31:0] pending_frame_id;
    (* ASYNC_REG="TRUE" *) reg req_meta, req_sync;
    (* ASYNC_REG="TRUE" *) reg ack_meta, ack_sync;
    // Bank selectors drive RAM enables; reset them synchronously in each domain.
    // The top-level reset synchronizers still assert display gating immediately.
    always @(posedge pixel_clk) begin
        if (!pixel_rst_n) begin
            req_meta<=0; req_sync<=0; ack_toggle<=0; display_bank<=0; display_valid<=0;
        end else begin
            req_meta<=req_toggle; req_sync<=req_meta;
            if (frame_start && req_sync!=ack_toggle) begin
                display_bank<=req_sync;
                display_valid<=1;
                ack_toggle<=req_sync;
            end
        end
    end
    always @(posedge sys_clk) begin
        if (!sys_rst_n) begin
            ack_meta<=0; ack_sync<=0; req_toggle<=0;
            write_bank<=1; swap_pending<=0; pending_frame_id<=0;
            swap_count<=0; displayed_frame_id<=0;
        end else begin
            ack_meta<=ack_toggle; ack_sync<=ack_meta;
            if (frame_complete && !swap_pending) begin
                req_toggle<=~req_toggle; swap_pending<=1;
                pending_frame_id<=completed_frame_id;
            end
            if (swap_pending && ack_sync==req_toggle) begin
                swap_pending<=0; write_bank<=~write_bank;
                swap_count<=swap_count+1'b1; displayed_frame_id<=pending_frame_id;
            end
        end
    end
endmodule
