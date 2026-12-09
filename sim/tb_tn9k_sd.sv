// Bench for intv_tn9k_sd: the register interface driven as the menu program
// will (the protocol of ../libs/sdcard-spi-6502-cc65/sdcard.c), against a
// model of an SDHC card in SPI mode and a PSRAM write model.
//   - init: 80 clocks, CMD0, CMD8, CMD55 + ACMD41 until ready, CMD58
//   - CMD17 of sector SECT, wait for the 0xFE token, stream the block
//   - the 256 words in the PSRAM model, the address increment, the CRC-32
`default_nettype none
`timescale 1ns / 1ps

module tb_tn9k_sd;
    logic clk = 1'b0;
    always #11.574 clk = ~clk;
    logic reset = 1'b1;

    logic        reg_we = 0;
    logic [3:0]  reg_addr = '0;
    logic [15:0] reg_wdata = '0, reg_rdata;
    logic        launch;
    logic [31:0] launch_map;
    logic [15:0] debug, ram_cfg;
    logic        dma_req, dma_ack = 0;
    logic [20:0] dma_addr;
    logic [15:0] dma_data;
    logic        sck, mosi, cs_n, miso;

    intv_tn9k_sd dut (.*, .sd_sck(sck), .sd_mosi(mosi), .sd_cs_n(cs_n), .sd_miso(miso));

    int unsigned errors = 0;

    // ------------------------------------------------------------ PSRAM write model
    logic [15:0] mem [0:'h1FFFFF];
    int          dwait = 0;
    always @(posedge clk) begin
        dma_ack <= 1'b0;
        if (dma_req && !dma_ack) begin
            if (dwait == 8) begin
                mem[dma_addr] <= dma_data;
                dma_ack <= 1'b1;
                dwait = 0;
            end else dwait++;
        end
    end

    // ------------------------------------------------------------ SDHC model, SPI mode 0
    localparam int SECT = 5;
    function automatic logic [7:0] sector_byte(input int n, input int i);
        return 8'((i * 7 + n) & 255);
    endfunction

    logic [7:0] rxsh = '0, txcur = 8'hFF;
    int         bitc = 0;
    logic [7:0] cmdb [0:5];
    int         cmdpos = 0;
    logic [7:0] q [$];
    int         acmd_tries = 0;
    logic       app = 0;
    logic       ready = 0;

    task automatic push(input logic [7:0] b); q.push_back(b); endtask

    task automatic do_cmd();
        int idx = cmdb[0][5:0];
        int arg = {cmdb[1], cmdb[2], cmdb[3], cmdb[4]};
        push(8'hFF);                                   // the card answers a byte late
        if (app) begin
            app = 0;
            if (idx == 41) begin
                if (acmd_tries >= 3) begin ready = 1; push(8'h00); end
                else begin acmd_tries++; push(8'h01); end
            end else push(8'h04);
        end else
            unique case (idx)
                0:  push(8'h01);
                8:  begin push(8'h01); push(8'h00); push(8'h00); push(8'h01); push(8'hAA); end
                55: begin app = 1; push(ready ? 8'h00 : 8'h01); end
                58: begin push(8'h00); push(8'hC0); push(8'hFF); push(8'h80); push(8'h00); end
                17: begin
                    if (arg != SECT && arg != SECT + 1) begin push(8'h04); errors++; $display("FAIL: CMD17 argument %0d", arg); end
                    else begin
                        push(8'h00); push(8'hFF); push(8'hFF); push(8'hFE);
                        for (int i = 0; i < 512; i++) push(sector_byte(int'(arg), i));
                        push(8'hDE); push(8'hAD);
                    end
                end
                default: push(8'h04);
            endcase
    endtask

    always @(negedge cs_n) begin bitc = 0; cmdpos = 0; txcur = 8'hFF; miso <= 1'b1; end
    always @(posedge cs_n) begin q = {}; miso <= 1'b1; end
    always @(posedge sck) if (!cs_n) begin
        rxsh = {rxsh[6:0], mosi};
        bitc++;
        if (bitc == 8) begin
            bitc = 0;
            if (cmdpos == 0 && rxsh[7:6] != 2'b01) begin end        // idle clocks
            else begin
                cmdb[cmdpos] = rxsh; cmdpos++;
                if (cmdpos == 6) begin cmdpos = 0; do_cmd(); end
            end
            txcur = q.size() > 0 ? q.pop_front() : 8'hFF;
        end
    end
    always @(negedge sck) if (!cs_n) miso <= txcur[7 - bitc];

    // ------------------------------------------------------------ "CPU" register access
    task automatic wr(input logic [3:0] a, input logic [15:0] d);
        @(posedge clk); reg_addr <= a; reg_wdata <= d; reg_we <= 1;
        @(posedge clk); reg_we <= 0;
    endtask
    task automatic rd(input logic [3:0] a, output logic [15:0] d);
        reg_addr <= a; @(posedge clk); @(posedge clk); d = reg_rdata;
    endtask
    task automatic wait_idle();
        logic [15:0] s;
        for (int t = 0; t < 2_000_000; t++) begin
            rd(4'd1, s);
            if (!s[15]) return;
        end
        $display("FAIL: busy stuck"); errors++; $finish;
    endtask
    task automatic xfer(input logic [7:0] tx, output logic [7:0] rx);
        logic [15:0] d;
        wr(4'd0, 16'(tx)); wait_idle(); rd(4'd0, d); rx = d[7:0];
    endtask
    task automatic cmd(input logic [7:0] c, input logic [31:0] arg, input logic [7:0] crc, output logic [7:0] r1);
        logic [7:0] x;
        xfer(8'hFF, x); xfer(c, x);
        xfer(arg[31:24], x); xfer(arg[23:16], x); xfer(arg[15:8], x); xfer(arg[7:0], x);
        xfer(crc, x);
        r1 = 8'hFF;
        for (int i = 0; i < 10 && r1 == 8'hFF; i++) xfer(8'hFF, r1);
    endtask

    logic [7:0]  r1, x;
    logic [15:0] d16;
    logic [31:0] want_crc, got_crc;
    initial begin
        repeat (5) @(posedge clk);
        reset <= 0;
        repeat (5) @(posedge clk);

        // power-up: 80 clocks with CS high, slow clock
        wr(4'd1, 16'h0002);
        for (int i = 0; i < 10; i++) xfer(8'hFF, x);
        wr(4'd1, 16'h0003);                                     // CS on, slow
        cmd(8'h40, 0, 8'h95, r1);
        if (r1 !== 8'h01) begin $display("FAIL: CMD0 -> %h", r1); errors++; end
        cmd(8'h48, 32'h1AA, 8'h87, r1);
        if (r1 !== 8'h01) begin $display("FAIL: CMD8 -> %h", r1); errors++; end
        for (int i = 0; i < 4; i++) xfer(8'hFF, x);
        wr(4'd1, 16'h0002); xfer(8'hFF, x); wr(4'd1, 16'h0003);
        r1 = 8'h01;
        for (int t = 0; t < 20 && r1 != 8'h00; t++) begin
            cmd(8'h77, 0, 8'h65, r1);
            cmd(8'h69, 32'h40000000, 8'hFF, r1);
        end
        if (r1 !== 8'h00) begin $display("FAIL: ACMD41 never ready"); errors++; end
        cmd(8'h7A, 0, 8'hFF, r1);
        xfer(8'hFF, x);
        if (r1 !== 8'h00 || x !== 8'hC0) begin $display("FAIL: CMD58 %h OCR %h", r1, x); errors++; end
        for (int i = 0; i < 3; i++) xfer(8'hFF, x);
        $display("  init done: ACMD41 tries %0d, CCS %b", acmd_tries, x[6]);

        // fast clock, read a sector
        wr(4'd1, 16'h0001);
        cmd(8'h51, 32'(SECT), 8'hFF, r1);
        if (r1 !== 8'h00) begin $display("FAIL: CMD17 -> %h", r1); errors++; end
        x = 8'hFF;
        for (int i = 0; i < 100 && x != 8'hFE; i++) xfer(8'hFF, x);
        if (x !== 8'hFE) begin $display("FAIL: no data token"); errors++; end
        wr(4'd2, 16'h1000); wr(4'd3, 16'h0002);                  // $021000
        wr(4'd11, 16'd0);
        wr(4'd4, 16'd0);
        wait_idle();
        for (int i = 0; i < 256; i++)
            if (mem[21'h021000 + i] !== {sector_byte(SECT, 2 * i), sector_byte(SECT, 2 * i + 1)}) begin
                if (errors < 8) $display("FAIL: word %0d = %h", i, mem[21'h021000 + i]);
                errors++;
            end
        rd(4'd2, d16);
        if (d16 !== 16'h1100) begin $display("FAIL: DMA address %h, want 1100", d16); errors++; end
        want_crc = 32'hFFFFFFFF;
        for (int i = 0; i < 512; i++) begin
            want_crc ^= 32'(sector_byte(SECT, i));
            for (int b = 0; b < 8; b++) want_crc = want_crc[0] ? (want_crc >> 1) ^ 32'hEDB88320 : want_crc >> 1;
        end
        want_crc = ~want_crc;
        rd(4'd9, d16); got_crc[15:0] = d16; rd(4'd10, d16); got_crc[31:16] = d16;
        if (got_crc !== want_crc) begin $display("FAIL: CRC %h, want %h", got_crc, want_crc); errors++; end
        else $display("  block ok: 256 words, CRC-32 %h", got_crc);
        // a second block with DMA_CMD bit 0: written, but the CRC stays
        cmd(8'h51, 32'(SECT + 1), 8'hFF, r1);
        x = 8'hFF;
        for (int i = 0; i < 100 && x != 8'hFE; i++) xfer(8'hFF, x);
        wr(4'd4, 16'd1);
        wait_idle();
        for (int i = 0; i < 256; i++)
            if (mem[21'h021100 + i] !== {sector_byte(SECT + 1, 2 * i), sector_byte(SECT + 1, 2 * i + 1)}) begin
                if (errors < 8) $display("FAIL: block 2 word %0d = %h", i, mem[21'h021100 + i]);
                errors++;
            end
        rd(4'd9, d16); got_crc[15:0] = d16; rd(4'd10, d16); got_crc[31:16] = d16;
        if (got_crc !== want_crc) begin $display("FAIL: CRC changed by a no-CRC block: %h", got_crc); errors++; end
        else $display("  no-CRC block ok: CRC kept");
        // a byte limit: only the first 100 bytes of the next blocks go into the CRC-32
        wr(4'd11, 16'd0); wr(4'd12, 16'd100); wr(4'd13, 16'd0);
        cmd(8'h51, 32'(SECT), 8'hFF, r1);
        x = 8'hFF;
        for (int i = 0; i < 100 && x != 8'hFE; i++) xfer(8'hFF, x);
        wr(4'd2, 16'h1200); wr(4'd3, 16'h0002);
        wr(4'd4, 16'd0);
        wait_idle();
        want_crc = 32'hFFFFFFFF;
        for (int i = 0; i < 100; i++) begin
            want_crc ^= 32'(sector_byte(SECT, i));
            for (int b = 0; b < 8; b++) want_crc = want_crc[0] ? (want_crc >> 1) ^ 32'hEDB88320 : want_crc >> 1;
        end
        want_crc = ~want_crc;
        rd(4'd9, d16); got_crc[15:0] = d16; rd(4'd10, d16); got_crc[31:16] = d16;
        if (got_crc !== want_crc) begin $display("FAIL: limited CRC %h, want %h", got_crc, want_crc); errors++; end
        else $display("  limited CRC ok: %h", got_crc);
        cmd(8'h51, 32'(SECT + 1), 8'hFF, r1);
        x = 8'hFF;
        for (int i = 0; i < 100 && x != 8'hFE; i++) xfer(8'hFF, x);
        wr(4'd4, 16'd0);
        wait_idle();
        rd(4'd9, d16); got_crc[15:0] = d16; rd(4'd10, d16); got_crc[31:16] = d16;
        if (got_crc !== want_crc) begin $display("FAIL: CRC moved past the limit: %h", got_crc); errors++; end
        else $display("  past the limit: CRC kept");
        wr(4'd1, 16'h0000);
        repeat (20) @(posedge clk);
        if (!cs_n) begin $display("FAIL: CS still asserted"); errors++; end

        // the cartridge RAM register
        wr(4'd14, 16'h8201);
        rd(4'd14, d16);
        if (d16 !== 16'h8201 || ram_cfg !== 16'h8201) begin $display("FAIL: RAM_CFG %h / %h", d16, ram_cfg); errors++; end

        // launch and debug registers
        wr(4'd5, 16'h3C00); wr(4'd6, 16'h0C00); wr(4'd8, 16'hBEEF);
        rd(4'd8, d16);
        if (d16 !== 16'hBEEF) begin $display("FAIL: debug register"); errors++; end
        fork
            wr(4'd7, 16'd1);
            begin repeat (6) @(posedge clk); end
        join
        if (launch_map !== 32'h0C003C00) begin $display("FAIL: launch map %h", launch_map); errors++; end

        $display("%0d errors", errors);
        if (errors == 0) $display("TB_SD pass");
        else $display("TB_SD FAIL");
        $finish;
    end
endmodule
