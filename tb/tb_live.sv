module tb_live;
    reg clk=0,rst_n=0;
    always #10 clk=~clk;
    wire [23:0] bus_rgb;
    pullup(bus_rgb[23]); pulldown(bus_rgb[15]); pulldown(bus_rgb[7]);
    wire pclk,de;
    lcd_top dut(.sys_clk(clk),.sys_rst_n(rst_n),.esp_spi_ready(1'b0),.esp_spi_miso(1'b0),.esp_uart_rx(1'b1),
                .lcd_clk(pclk),.lcd_de(de),.lcd_rgb(bus_rgb));
    reg [7:0] packets[0:466559], pixels[0:230399], inputs[0:2351], scores[0:17];
    reg tstart=0,tdone=0,tvalid=0;
    reg [7:0] tdata=0;
    integer which=0,ni=0,ns=0;
    initial begin
        $readmemh("packets.hex",packets); $readmemh("pixels.hex",pixels);
        $readmemh("input.hex",inputs); $readmemh("scores.hex",scores);
        force dut.spi_start=tstart; force dut.spi_done=tdone;
        force dut.spi_byte_valid=tvalid; force dut.spi_byte_data=tdata;
        repeat(8) @(negedge clk); rst_n=1;
        repeat(10) @(negedge clk);
        if (dut.lcd_id!==16'h7084) $fatal(1,"LCD ID");
        for (integer n=0;n<3;n++) begin
            which=n; ni=0; ns=0;
            for(integer c=0;c<60;c++) send_packet(n,c,0);
            wait(dut.swap_count==n+1);
            if(ni!=784 || ns!=6 || dut.displayed_frame_id!=n+1) $fatal(1,"frame pairing");
            check_visible(n);
        end
        send_packet(0,0,1);
        repeat(30) @(negedge clk);
        if(dut.payload_crc_error_count!=1 || dut.swap_count!=3 || dut.frame_count!=3) $fatal(1,"CRC guard");
        $display("TEST_PASS: 3 camera frames, 2352 CNN inputs, 18 real logits, 1152000 LCD pixels, both polarities, flat ROI and CRC rejection");
        $finish;
    end
    task send_packet(input integer f,c,corrupt);
        @(negedge clk); tstart=1;
        @(negedge clk); tstart=0;
        for(integer n=0;n<2592;n++) begin
            tvalid=1; tdata=packets[(f*60+c)*2592+n] ^ (corrupt && n==100 ? 8'h01 : 0);
            @(negedge clk);
        end
        tvalid=0; tdone=1; @(negedge clk); tdone=0;
    endtask
    always @(posedge clk) if(rst_n) begin
        if(dut.network.sending && dut.network.ready) begin
            if(dut.cnn_byte !== inputs[which*784+ni]) $fatal(1,"input %0d:%0d",which,ni);
            ni++;
        end
        if(dut.network.score_valid) begin
            if(ns>=6 || dut.network.score_last !== (ns==5) || dut.network.score !== scores[which*6+ns]) $fatal(1,"score %0d:%0d",which,ns);
            ns++;
        end
    end
    task check_visible(input integer f);
        integer x,y,count,best,fp;
        reg [7:0] px;
        reg [23:0] expected;
        best=0;
        for(integer c=1;c<6;c++) if($signed(scores[f*6+c])>$signed(scores[f*6+best])) best=c;
        wait(dut.frame_start); @(negedge pclk); count=0;
        fp=$fopen($sformatf("scan_%0d.rgb",f),"wb");
        while(count<384000) begin
            @(negedge pclk);
            if(de) begin
                x=count%800; y=count/800;
                if(dut.output_xpos!==x || dut.output_ypos!==y || $isunknown(bus_rgb)) $fatal(1,"raster %0d",count);
                if(x>=40 && x<360 && y>=120 && y<360) begin
                    px=pixels[f*76800+(y-120)*320+x-40];
                    expected={px[7:5],px[7:5],px[7:6],px[4:2],px[4:2],px[4:3],{4{px[1:0]}}};
                    if(x>=142 && x<258 && y>=182 && y<298 && !(x>=144 && x<256 && y>=184 && y<296)) expected=24'hffbe4a;
                    if(bus_rgb!==expected) $fatal(1,"preview f=%0d x=%0d y=%0d",f,x,y);
                end
                $fwrite(fp,"%c%c%c",bus_rgb[23:16],bus_rgb[15:8],bus_rgb[7:0]);
                count++;
            end
        end
        $fclose(fp);
    endtask
    initial begin #600000000; $fatal(1,"Simulation timed out"); end
endmodule
