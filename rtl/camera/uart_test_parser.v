`timescale 1ns/1ps

// 55 AA seq[7:0] seq[15:8] seq[23:16] seq[31:24] XOR 0D.
// Boot messages are ignored; a sequence restart at zero is accepted.
module uart_test_parser #(
    parameter integer BYTE_TIMEOUT_CLKS = 1_000_000 // 20 ms at 50 MHz.
) (
    input wire clk,
    input wire rst_n,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire framing_error,
    output reg packet_valid,
    output reg packet_error,
    output reg sequence_error,
    output reg [31:0] last_sequence,
    output reg [31:0] packet_count,
    output reg [31:0] bad_packet_count,
    output reg [31:0] gap_count,
    output reg [31:0] restart_count
);
    localparam [1:0] WAIT_55=0, WAIT_AA=1, BODY=2;
    localparam integer TIMEOUT_W = (BYTE_TIMEOUT_CLKS > 1) ?
                                   $clog2(BYTE_TIMEOUT_CLKS) : 1;
    reg [1:0] state;
    reg [2:0] body_index;
    reg [31:0] sequence_buf;
    reg [7:0] calculated_xor, received_xor;
    reg have_sequence;
    reg [TIMEOUT_W-1:0] idle_count;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= WAIT_55;
            body_index <= 0;
            sequence_buf <= 0;
            calculated_xor <= 0;
            received_xor <= 0;
            have_sequence <= 0;
            idle_count <= 0;
            packet_valid <= 0;
            packet_error <= 0;
            sequence_error <= 0;
            last_sequence <= 0;
            packet_count <= 0;
            bad_packet_count <= 0;
            gap_count <= 0;
            restart_count <= 0;
        end else begin
            packet_valid <= 0;
            packet_error <= 0;
            sequence_error <= 0;
            if (framing_error) begin
                state <= WAIT_55;
                idle_count <= 0;
                packet_error <= 1;
                bad_packet_count <= bad_packet_count + 1'b1;
            end else if (rx_valid) begin
                idle_count <= 0;
                case (state)
                    WAIT_55: if (rx_data == 8'h55) state <= WAIT_AA;
                    WAIT_AA: if (rx_data == 8'hAA) begin
                        state <= BODY;
                        body_index <= 0;
                        sequence_buf <= 0;
                        calculated_xor <= 0;
                    end else if (rx_data != 8'h55) state <= WAIT_55;
                    BODY: begin
                        case (body_index)
                            0: sequence_buf[7:0] <= rx_data;
                            1: sequence_buf[15:8] <= rx_data;
                            2: sequence_buf[23:16] <= rx_data;
                            3: sequence_buf[31:24] <= rx_data;
                            4: received_xor <= rx_data;
                            default: begin
                                if (rx_data == 8'h0D &&
                                    received_xor == calculated_xor) begin
                                    packet_valid <= 1;
                                    packet_count <= packet_count + 1'b1;
                                    last_sequence <= sequence_buf;
                                    have_sequence <= 1;
                                    if (have_sequence &&
                                        sequence_buf != last_sequence + 32'd1) begin
                                        if (sequence_buf == 0)
                                            restart_count <= restart_count + 1'b1;
                                        else begin
                                            gap_count <= gap_count + 1'b1;
                                            sequence_error <= 1;
                                        end
                                    end
                                    state <= WAIT_55;
                                end else begin
                                    packet_error <= 1;
                                    bad_packet_count <= bad_packet_count + 1'b1;
                                    // A failed tail may be the next header's 55.
                                    state <= (rx_data == 8'h55) ? WAIT_AA : WAIT_55;
                                end
                            end
                        endcase
                        if (body_index < 4)
                            calculated_xor <= calculated_xor ^ rx_data;
                        if (body_index < 5) body_index <= body_index + 1'b1;
                    end
                    default: state <= WAIT_55;
                endcase
            end else if (state != WAIT_55) begin
                if (idle_count == BYTE_TIMEOUT_CLKS - 1) begin
                    state <= WAIT_55;
                    idle_count <= 0;
                    packet_error <= 1;
                    bad_packet_count <= bad_packet_count + 1'b1;
                end else idle_count <= idle_count + 1'b1;
            end else idle_count <= 0;
        end
    end
endmodule
