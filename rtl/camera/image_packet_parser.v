`timescale 1ns/1ps

// EIMG v1: 32-byte header + 2560-byte RGB565 payload (4 rows of QVGA).
// Write speculative payload only to the inactive bank; commit only all 60 good chunks.
module image_packet_parser #(
    parameter integer FRAME_GAP_CLKS=25_000_000
) (
    input wire clk, rst_n,
    input wire transfer_start, transfer_done, transfer_abort, transport_timeout,
    input wire byte_valid,
    input wire [7:0] byte_data,
    input wire ready_dip_pulse,
    input wire [15:0] ready_dip_bits, sampled_bits,
    output reg wr_en,
    output reg [16:0] wr_addr,
    output reg [15:0] wr_data,
    output reg packet_valid, packet_error, frame_complete,
    output reg frame_active,
    output reg [5:0] next_chunk,
    output reg [31:0] completed_frame_id,
    output reg [31:0] good_count, bad_count, payload_crc_error_count,
    output reg [31:0] header_error_count, order_error_count,
    output reg [31:0] frame_count, frame_drop_count, frame_timeout_count,
    output reg [3:0] last_error_flags,
    output reg [31:0] last_error_frame_id, last_error_calculated_crc, last_error_received_crc,
    output reg [31:0] last_error_header_crc, last_error_calculated_header_crc,
    output reg [15:0] last_error_chunk, last_error_sampled_bits,
    output reg [11:0] last_error_byte_count,
    output reg last_error_ready_dipped,
    output reg [15:0] last_error_ready_dip_bits
);
    reg [7:0] header [0:31];
    reg [11:0] count;
    reg [31:0] header_crc_state, payload_crc_state, active_frame_id;
    reg header_ok, order_bad, chunk_accepted;
    reg [7:0] high_byte;
    reg packet_ready_dipped;
    reg [15:0] packet_ready_dip_bits;
    localparam integer GAP_W=$clog2(FRAME_GAP_CLKS+1);
    reg [GAP_W-1:0] gap_timer;
    wire [31:0] incoming_frame_id={header[11],header[10],header[9],header[8]};
    wire [31:0] incoming_offset={header[15],header[14],header[13],header[12]};
    wire [15:0] incoming_chunk={header[23],header[22]};
    wire [31:0] expected_offset=({16'd0,incoming_chunk}<<11)+({16'd0,incoming_chunk}<<9);
    wire [31:0] expected_payload_crc={header[27],header[26],header[25],header[24]};
    wire [31:0] expected_header_crc={header[31],header[30],header[29],header[28]};
    wire [31:0] calculated_crc=payload_crc_state^32'hFFFFFFFF;
    wire [31:0] calculated_header_crc=header_crc_state^32'hFFFFFFFF;
    wire valid_fields=header[0]==8'h45 && header[1]==8'h49 && header[2]==8'h4d && header[3]==8'h47 &&
        header[4]==1 && (header[5]==1 || header[5]==2) && header[6]==1 &&
        header[7]==(incoming_chunk==0 ? 8'd1 : incoming_chunk==59 ? 8'd2 : 8'd0) &&
        {header[17],header[16]}==320 && {header[19],header[18]}==240 &&
        {header[21],header[20]}==2560 && incoming_chunk<60 && incoming_offset==expected_offset;
    wire [3:0] final_flags={calculated_crc!=expected_payload_crc,order_bad,!header_ok,count!=2592};
    function [31:0] crc_byte;
        input [31:0] previous;
        input [7:0] value;
        reg [31:0] c;
        integer k;
        begin
            c=previous^{24'd0,value};
            for (k=0;k<8;k=k+1) c=c[0] ? (c>>1)^32'hEDB88320 : (c>>1);
            crc_byte=c;
        end
    endfunction
    // Called only when a packet/active-frame failure is established.
    task snapshot_error;
        input [3:0] flags;
        begin
            last_error_flags<=flags;
            last_error_frame_id<=incoming_frame_id;
            last_error_chunk<=incoming_chunk;
            last_error_calculated_crc<=calculated_crc;
            last_error_received_crc<=expected_payload_crc;
            last_error_header_crc<=expected_header_crc;
            last_error_calculated_header_crc<=calculated_header_crc;
            last_error_sampled_bits<=sampled_bits;
            last_error_byte_count<=count;
            last_error_ready_dipped<=packet_ready_dipped;
            last_error_ready_dip_bits<=packet_ready_dip_bits;
        end
    endtask
    integer i;
    // RAM address/data/en are reset synchronously to avoid asynchronous RAM control changes.
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i=0;i<32;i=i+1) header[i]<=0;
            count<=0; header_crc_state<=32'hFFFFFFFF; payload_crc_state<=32'hFFFFFFFF;
            header_ok<=0; order_bad<=0; chunk_accepted<=0; high_byte<=0;
            active_frame_id<=0; frame_active<=0; next_chunk<=0; gap_timer<=0;
            packet_ready_dipped<=0; packet_ready_dip_bits<=0;
            wr_en<=0; wr_addr<=0; wr_data<=0;
            packet_valid<=0; packet_error<=0; frame_complete<=0; completed_frame_id<=0;
            good_count<=0; bad_count<=0; payload_crc_error_count<=0;
            header_error_count<=0; order_error_count<=0;
            frame_count<=0; frame_drop_count<=0; frame_timeout_count<=0;
            last_error_flags<=0; last_error_frame_id<=0; last_error_chunk<=0;
            last_error_calculated_crc<=0; last_error_received_crc<=0;
            last_error_header_crc<=0; last_error_calculated_header_crc<=0;
            last_error_sampled_bits<=0; last_error_byte_count<=0;
            last_error_ready_dipped<=0; last_error_ready_dip_bits<=0;
        end else begin
            wr_en<=0; packet_valid<=0; packet_error<=0; frame_complete<=0;
            if (!frame_active || byte_valid || transfer_start) gap_timer<=0;
            else if (gap_timer<FRAME_GAP_CLKS-1) gap_timer<=gap_timer+1'b1;
            if (ready_dip_pulse && !packet_ready_dipped) begin
                packet_ready_dipped<=1; packet_ready_dip_bits<=ready_dip_bits;
            end
            if (transfer_start) begin
                count<=0; header_crc_state<=32'hFFFFFFFF; payload_crc_state<=32'hFFFFFFFF;
                header_ok<=0; order_bad<=0; chunk_accepted<=0;
                packet_ready_dipped<=0; packet_ready_dip_bits<=0;
            end else if (transfer_abort) begin
                packet_error<=1; bad_count<=bad_count+1'b1;
                snapshot_error(4'h1);
                if (frame_active) frame_drop_count<=frame_drop_count+1'b1;
                frame_active<=0; next_chunk<=0;
            end else if (transfer_done) begin
                if (final_flags!=0) begin
                    packet_error<=1; bad_count<=bad_count+1'b1;
                    snapshot_error(final_flags);
                    if (calculated_crc!=expected_payload_crc) payload_crc_error_count<=payload_crc_error_count+1'b1;
                    if (!header_ok) header_error_count<=header_error_count+1'b1;
                    if (order_bad) order_error_count<=order_error_count+1'b1;
                    if (frame_active) frame_drop_count<=frame_drop_count+1'b1;
                    frame_active<=0; next_chunk<=0;
                end else begin
                    packet_valid<=1; good_count<=good_count+1'b1;
                    if (incoming_chunk==59) begin
                        frame_complete<=1; frame_count<=frame_count+1'b1;
                        completed_frame_id<=incoming_frame_id;
                        frame_active<=0; next_chunk<=0;
                    end else next_chunk<=incoming_chunk[5:0]+1'b1;
                end
            end else if (byte_valid) begin
                if (count<32) begin
                    header[count]<=byte_data;
                    if (count<28) header_crc_state<=crc_byte(header_crc_state,byte_data);
                    if (count==31) begin
                        header_ok<=valid_fields && calculated_header_crc=={byte_data,header[30],header[29],header[28]};
                        if (valid_fields && calculated_header_crc=={byte_data,header[30],header[29],header[28]}) begin
                            if (incoming_chunk==0) begin
                                if (frame_active) frame_drop_count<=frame_drop_count+1'b1;
                                frame_active<=1; next_chunk<=0; active_frame_id<=incoming_frame_id;
                                chunk_accepted<=1;
                            end else if (frame_active && incoming_frame_id==active_frame_id && incoming_chunk=={10'd0,next_chunk})
                                chunk_accepted<=1;
                            else order_bad<=1;
                        end
                    end
                end else if (count<2592) begin
                    payload_crc_state<=crc_byte(payload_crc_state,byte_data);
                    if (header_ok && chunk_accepted) begin
                        if (!count[0]) high_byte<=byte_data;
                        else begin
                            wr_en<=1;
                            wr_addr<=incoming_offset[17:1]+((count-12'd32)>>1);
                            wr_data<={high_byte,byte_data};
                        end
                    end
                end
                if (count<4095) count<=count+1'b1;
            end
            // Link timeout/gap discards an incomplete frame, never the displayed bank.
            // Do not cancel a frame on the same edge that a byte/transaction makes progress.
            if (frame_active && (transport_timeout ||
                (gap_timer==FRAME_GAP_CLKS-1 && !byte_valid && !transfer_start && !transfer_done && !transfer_abort))) begin
                frame_active<=0; next_chunk<=0;
                frame_drop_count<=frame_drop_count+1'b1;
                frame_timeout_count<=frame_timeout_count+1'b1;
                snapshot_error(4'h1);
            end
        end
    end
endmodule
