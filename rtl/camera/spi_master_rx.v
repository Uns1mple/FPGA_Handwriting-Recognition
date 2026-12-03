`timescale 1ns/1ps

// Mode 1, MSB first, FPGA master. 50 MHz / (2*8) = 3.125 MHz.
// MISO is captured only at a falling SCLK edge, then consumed one clk later.
module spi_master_rx #(
    parameter integer HALF_CLKS=8,
    parameter integer PACKET_BYTES=256,
    parameter integer WAIT_LOW_CLKS=5_000_000,
    parameter integer READY_STABLE_CLKS=8,
    parameter integer TRANSFER_TIMEOUT_CLKS=PACKET_BYTES*8*2*HALF_CLKS+8*HALF_CLKS+32
) (
    input wire clk, rst_n,
    input wire allow_start,
    input wire ready_async, miso,
    output reg sclk, cs_n,
    output wire mosi,
    output wire ready_sync, busy,
    output reg [7:0] byte_data,
    output reg byte_valid, transfer_start, transfer_done, transfer_abort,
    output reg timeout_pulse,
    output reg [31:0] timeout_count, abort_count,
    output wire [2:0] debug_state,
    output wire debug_ready_meta,
    output reg [15:0] debug_sampled_bits, debug_abort_bits,
    output reg [2:0] debug_abort_state,
    output reg [31:0] ready_dip_count,
    output reg [15:0] debug_ready_dip_bits,
    output reg ready_dip_pulse,
    output wire ready_start_qualified
);
    localparam [2:0] WAIT_READY=0, GUARD=1, SHIFT=2, HOLD=3, WAIT_LOW=4;
    localparam integer TIMER_W=$clog2(2*HALF_CLKS+1);
    localparam integer WAIT_W=$clog2(WAIT_LOW_CLKS+1);
    localparam integer READY_W=$clog2(READY_STABLE_CLKS+1);
    localparam integer TRANSFER_W=$clog2(TRANSFER_TIMEOUT_CLKS+1);
    localparam integer PACKET_BITS=PACKET_BYTES*8;
    (* ASYNC_REG="TRUE" *) reg ready_meta, ready_sample;
    // Keep the dedicated input sampling FF for the explicit return timing constraint.
    (* DONT_TOUCH="TRUE" *) reg miso_sample;
    reg [2:0] state, bit_index;
    reg [15:0] byte_index;
    reg [TIMER_W-1:0] timer;
    reg [WAIT_W-1:0] wait_timer;
    reg [7:0] rx_shift;
    reg sample_pending;
    reg ready_previous;
    reg [READY_W-1:0] ready_high_count, ready_low_count;
    reg [TRANSFER_W-1:0] transfer_timer;
    wire [15:0] effective_sampled_bits=debug_sampled_bits+
        ((state==SHIFT && timer==0 && sclk) ? 16'd1 : 16'd0);
    assign ready_sync=ready_sample;
    assign busy=!cs_n;
    assign mosi=1'b0;
    assign debug_state=state;
    assign debug_ready_meta=ready_meta;
    assign ready_start_qualified=(allow_start && state==WAIT_READY && ready_sample &&
                                 ready_high_count==READY_STABLE_CLKS-1);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin ready_meta<=0; ready_sample<=0; end
        else begin ready_meta<=ready_async; ready_sample<=ready_meta; end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=WAIT_READY; sclk<=0; cs_n<=1;
            timer<=0; wait_timer<=0; bit_index<=0; byte_index<=0;
            rx_shift<=0; miso_sample<=0; sample_pending<=0;
            byte_data<=0; byte_valid<=0;
            transfer_start<=0; transfer_done<=0; transfer_abort<=0;
            timeout_pulse<=0; timeout_count<=0; abort_count<=0;
            debug_sampled_bits<=0; debug_abort_bits<=0; debug_abort_state<=0;
            ready_previous<=0; ready_high_count<=0; ready_low_count<=0;
            transfer_timer<=0; ready_dip_count<=0; debug_ready_dip_bits<=0; ready_dip_pulse<=0;
        end else begin
            byte_valid<=0; transfer_start<=0; transfer_done<=0;
            transfer_abort<=0; timeout_pulse<=0; sample_pending<=0;
            ready_dip_pulse<=0; ready_previous<=ready_sample;
            if (state==WAIT_READY && ready_sample) begin
                if (ready_high_count<READY_STABLE_CLKS-1) ready_high_count<=ready_high_count+1'b1;
            end else ready_high_count<=0;
            if (!cs_n) transfer_timer<=transfer_timer+1'b1;
            else transfer_timer<=0;
            // READY qualifies a queued transaction before CS. It is not a bit-
            // level data-valid signal. Preserve observed dips as diagnostics.
            if ((state==GUARD || state==SHIFT) && ready_previous && !ready_sample &&
                effective_sampled_bits<PACKET_BITS) begin
                ready_dip_count<=ready_dip_count+1'b1;
                ready_dip_pulse<=1;
                debug_ready_dip_bits<=effective_sampled_bits;
            end
            case (state)
                WAIT_READY: if (ready_start_qualified) begin
                    cs_n<=0; sclk<=0;
                    timer<=2*HALF_CLKS-1;
                    bit_index<=0; byte_index<=0; rx_shift<=0;
                    transfer_start<=1; state<=GUARD;
                    debug_sampled_bits<=0;
                    transfer_timer<=0;
                end
                GUARD: if (timer!=0) timer<=timer-1'b1;
                    else begin timer<=HALF_CLKS-1; state<=SHIFT; end
                SHIFT: if (timer!=0) timer<=timer-1'b1;
                    else begin
                        timer<=HALF_CLKS-1;
                        sclk<=~sclk;
                        if (sclk) begin
                            miso_sample<=miso;
                            sample_pending<=1;
                            debug_sampled_bits<=debug_sampled_bits+1'b1;
                        end
                    end
                HOLD: if (timer!=0) timer<=timer-1'b1;
                    else begin
                        cs_n<=1; sclk<=0; transfer_done<=1;
                        state<=WAIT_LOW; wait_timer<=0; ready_low_count<=0;
                    end
                // Require a fresh, stable low phase AFTER CS ends. A dip while
                // the current transaction is active cannot rearm the next one.
                WAIT_LOW: if (!ready_sample && ready_low_count==READY_STABLE_CLKS-1) begin
                        state<=WAIT_READY; wait_timer<=0; ready_low_count<=0;
                    end else begin
                        if (!ready_sample) ready_low_count<=ready_low_count+1'b1;
                        else ready_low_count<=0;
                        if (wait_timer==WAIT_LOW_CLKS-1) begin
                            timeout_pulse<=1; timeout_count<=timeout_count+1'b1;
                            wait_timer<=0; // Stale high or noisy READY never rereads a packet.
                        end else wait_timer<=wait_timer+1'b1;
                    end
                default: begin
                    state<=WAIT_LOW; cs_n<=1; sclk<=0; transfer_abort<=1;
                    abort_count<=abort_count+1'b1; debug_abort_bits<=effective_sampled_bits;
                    debug_abort_state<=state; wait_timer<=0; ready_low_count<=0;
                end
            endcase
            if (sample_pending && state==SHIFT) begin
                rx_shift<={rx_shift[6:0],miso_sample};
                if (bit_index==7) begin
                    byte_data<={rx_shift[6:0],miso_sample};
                    byte_valid<=1;
                    bit_index<=0;
                    if (byte_index==PACKET_BYTES-1) begin
                        state<=HOLD; timer<=HALF_CLKS-1;
                    end else byte_index<=byte_index+1'b1;
                end else bit_index<=bit_index+1'b1;
            end
            // A started SPI transaction runs for the agreed fixed length.
            // A real slave reset/lost data is rejected by header/pattern/CRC.
            // Keep a bounded watchdog for a stalled master; do not abort on READY dips.
            if (!cs_n && transfer_timer==TRANSFER_TIMEOUT_CLKS-1) begin
                cs_n<=1; sclk<=0; sample_pending<=0; byte_valid<=0;
                transfer_abort<=1; abort_count<=abort_count+1'b1;
                // Include a normally scheduled sampling edge on this same clk.
                // A forced SCLK fall while aborting is not counted as a read sample.
                debug_abort_bits<=effective_sampled_bits;
                debug_abort_state<=state;
                state<=WAIT_LOW; wait_timer<=0; ready_low_count<=0;
            end
        end
    end
endmodule
