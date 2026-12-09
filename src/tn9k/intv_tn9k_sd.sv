// SD card access for the menu program (CP1610): an SPI master, a block
// streamer into the PSRAM, and the launch / debug registers. The menu runs
// from the PSRAM as a cartridge and sees these registers through the cartridge
// port (intv_tn9k_mem decodes CPU $4000-$400F while in menu mode).
//
// Registers (reg_addr = CPU address[3:0]; 16-bit words, low byte used by SPI):
//   0 SPI_DATA   w: send that byte (needs idle)   r: the last byte received
//   1 SPI_CTRL   w: bit 0 = CS asserted (pin low), bit 1 = slow clock (init)
//                r: bit 15 busy (SPI byte or block stream), bit 1:0 as written
//   2 DMA_LO     PSRAM word address [15:0]
//   3 DMA_HI     PSRAM word address [20:16]
//   4 DMA_CMD    w: stream a block: 512 bytes from the card (after the 0xFE
//                token) are written as 256 big-endian words from DMA_ADDR on,
//                then the 2 CRC bytes are read and dropped. DMA_ADDR += 256.
//                bit 0 of the value written: leave the block out of the CRC-32
//                (FAT sectors read between the blocks of a file).
//                r: bit 15 busy
//   5 MAP_LO     game page map [15:0]   (bit n: CPU $n800-$nFFF is ROM)
//   6 MAP_HI     game page map [31:16]
//   7 LAUNCH     w: start the game: machine reset with the game's page map
//   8 DEBUG      w: shown by the UART report (MD)  r: back
//   9 CRC_LO / 10 CRC_HI   r: CRC-32 of the bytes streamed since CRC_CLR
//   11 CRC_CLR   w: restart the CRC-32 (and lift the byte limit)
//   14 RAM_CFG   w: the game's cartridge RAM (8 bits wide): bit 15 on, bits 10:8 shift
//                (cells = 2048 >> shift), bits 4:0 CPU page ($n800 = page n)
//   12 LIM_LO / 13 LIM_HI   w: the CRC-32 takes only this many more bytes (the file's
//                size: the last sector of a file holds more than the file)
//
// SCK = clk / 8 (5.4 MHz at 43.2 MHz) or clk / 128 (338 kHz, card init),
// mode 0, MSB first.

`default_nettype none

module intv_tn9k_sd (
    input  wire logic        clk,
    input  wire logic        reset,

    input  wire logic        reg_we,
    input  wire logic [3:0]  reg_addr,
    input  wire logic [15:0] reg_wdata,
    output logic [15:0]      reg_rdata,

    output logic             launch,           // one clock
    output logic [31:0]      launch_map,
    output logic [15:0]      debug,
    output logic [15:0]      ram_cfg,          // register 14, latched by intv_tn9k_mem at launch

    output logic             dma_req,          // level, until dma_ack
    output logic [20:0]      dma_addr,
    output logic [15:0]      dma_data,
    input  wire logic        dma_ack,

    output logic             sd_sck,
    output logic             sd_mosi,
    output logic             sd_cs_n,
    input  wire logic        sd_miso
);
    // ------------------------------------------------------------ SPI byte engine
    logic        slow = 1'b1, cs = 1'b0;
    logic        sp_busy = 1'b0, sp_start = 1'b0;
    logic [7:0]  sp_tx = '0, sp_rx = '0, sp_sh = '0;
    logic [3:0]  sp_cnt = '0;             // half-bit edges left (16)
    logic [6:0]  sp_div = '0;
    wire  [6:0]  half = slow ? 7'd63 : 7'd3;
    logic        sp_done = 1'b0;          // one clock
    wire         dma_busy;

    initial begin sd_sck = 1'b0; sd_mosi = 1'b1; sd_cs_n = 1'b1; end

    always_ff @(posedge clk) begin
        sp_done <= 1'b0;
        sd_cs_n <= !cs;
        if (reset) begin
            sp_busy <= 1'b0;
            sd_sck  <= 1'b0;
            sd_mosi <= 1'b1;
        end else if (!sp_busy) begin
            if (sp_start) begin
                sp_busy <= 1'b1;
                sp_sh   <= dma_busy ? 8'hFF : sp_tx;      // the streamer sends 0xFF
                sd_mosi <= dma_busy ? 1'b1 : sp_tx[7];
                sp_cnt  <= 4'd0;
                sp_div  <= half;
            end
        end else if (sp_div != 0)
            sp_div <= sp_div - 7'd1;
        else begin
            sp_div <= half;
            sp_cnt <= sp_cnt + 4'd1;
            if (!sp_cnt[0]) begin                     // rising edge: the card's bit is valid
                sd_sck <= 1'b1;
                sp_sh  <= {sp_sh[6:0], sd_miso};
            end else begin                            // falling edge: next bit out
                sd_sck  <= 1'b0;
                sd_mosi <= sp_sh[7];
                if (sp_cnt == 4'd15) begin
                    sp_busy <= 1'b0;
                    sp_rx   <= sp_sh;
                    sp_done <= 1'b1;
                    sd_mosi <= 1'b1;
                end
            end
        end
    end

    // ------------------------------------------------------------ CRC-32 of the stream
    logic [31:0] crc = 32'hFFFFFFFF;
    logic        crc_clr = 1'b0;
    logic        no_crc  = 1'b0;     // DMA_CMD bit 0: this block is not added to the CRC
    logic [31:0] lim = 32'hFFFFFFFF; // bytes the CRC still takes
    logic        lim_lo_set = 1'b0, lim_hi_set = 1'b0;
    logic [15:0] lim_val = '0;
    wire         crc_on = !no_crc && lim != 32'd0;
    function automatic logic [31:0] crc8(input logic [31:0] c, input logic [7:0] d);
        logic [31:0] r;
        r = c ^ {24'd0, d};
        for (int i = 0; i < 8; i++) r = r[0] ? (r >> 1) ^ 32'hEDB88320 : r >> 1;
        return r;
    endfunction

    // ------------------------------------------------------------ block streamer
    typedef enum logic [2:0] {D_IDLE, D_HI, D_HI_W, D_LO, D_LO_W, D_WR, D_CRC, D_CRC_W} dst_t;
    dst_t        dst = D_IDLE;
    logic [8:0]  words = '0;
    logic [7:0]  hi = '0;
    logic        dma_start = 1'b0;
    logic        d_tx = 1'b0;             // starts a byte from the streamer
    logic [1:0]  crcb = '0;

    initial begin dma_req = 1'b0; dma_addr = '0; dma_data = '0; end

    assign dma_busy = dst != D_IDLE;

    always_ff @(posedge clk) begin
        d_tx <= 1'b0;
        if (reset) begin
            dst     <= D_IDLE;
            dma_req <= 1'b0;
        end else begin
            unique case (dst)
                D_IDLE:
                    if (dma_start) begin
                        words <= '0;
                        dst   <= D_HI;
                    end
                D_HI: begin
                    if (!sp_busy && !sp_start) begin d_tx <= 1'b1; dst <= D_HI_W; end
                end
                D_HI_W:
                    if (sp_done) begin hi <= sp_rx; if (crc_on) begin crc <= crc8(crc, sp_rx); lim <= lim - 32'd1; end dst <= D_LO; end
                D_LO:
                    if (!sp_busy && !sp_start) begin d_tx <= 1'b1; dst <= D_LO_W; end
                D_LO_W:
                    if (sp_done) begin
                        if (crc_on) begin crc <= crc8(crc, sp_rx); lim <= lim - 32'd1; end
                        dma_data <= {hi, sp_rx};
                        dma_req  <= 1'b1;
                        dst      <= D_WR;
                    end
                D_WR:
                    if (dma_ack) begin
                        dma_req  <= 1'b0;
                        words    <= words + 9'd1;
                        if (words == 9'd255) begin crcb <= '0; dst <= D_CRC; end
                        else                 dst <= D_HI;
                    end
                D_CRC:
                    if (!sp_busy && !sp_start) begin d_tx <= 1'b1; dst <= D_CRC_W; end
                D_CRC_W:
                    if (sp_done) begin
                        crcb <= crcb + 2'd1;
                        dst  <= crcb == 2'd1 ? D_IDLE : D_CRC;
                    end
                default: dst <= D_IDLE;
            endcase
        end
        // the CRC restarts on request (not while a block runs)
        if (crc_clr) begin crc <= 32'hFFFFFFFF; lim <= 32'hFFFFFFFF; end
        if (lim_lo_set) lim[15:0]  <= lim_val;
        if (lim_hi_set) lim[31:16] <= lim_val;
    end

    // ------------------------------------------------------------ registers
    logic [15:0] map_lo = '0, map_hi = '0;
    initial begin ram_cfg = '0; launch = 1'b0; debug = '0; launch_map = '0; dma_start = 1'b0; end

    always_ff @(posedge clk) begin
        launch    <= 1'b0;
        dma_start <= 1'b0;
        crc_clr   <= 1'b0;
        lim_lo_set <= 1'b0;
        lim_hi_set <= 1'b0;
        sp_start  <= d_tx;
        if (dst == D_WR && dma_ack) dma_addr <= dma_addr + 21'd1;
        if (reset) begin
            slow <= 1'b1;
            cs   <= 1'b0;
        end else if (reg_we) begin
            unique case (reg_addr)
                4'd0: if (!sp_busy && !dma_busy) begin sp_tx <= reg_wdata[7:0]; sp_start <= 1'b1; end
                4'd1: begin cs <= reg_wdata[0]; slow <= reg_wdata[1]; end
                4'd2: dma_addr[15:0]  <= reg_wdata;
                4'd3: dma_addr[20:16] <= reg_wdata[4:0];
                4'd4: if (!sp_busy && !dma_busy) begin dma_start <= 1'b1; no_crc <= reg_wdata[0]; end
                4'd5: map_lo <= reg_wdata;
                4'd6: map_hi <= reg_wdata;
                4'd7: begin launch <= 1'b1; launch_map <= {map_hi, map_lo}; end
                4'd8: debug <= reg_wdata;
                4'd11: crc_clr <= 1'b1;
                4'd12: begin lim_val <= reg_wdata; lim_lo_set <= 1'b1; end
                4'd13: begin lim_val <= reg_wdata; lim_hi_set <= 1'b1; end
                4'd14: ram_cfg <= reg_wdata;
                default: ;
            endcase
        end
    end

    always_comb begin
        unique case (reg_addr)
            4'd0:  reg_rdata = {8'd0, sp_rx};
            4'd1:  reg_rdata = {sp_busy || dma_busy || sp_start, 13'd0, slow, cs};
            4'd2:  reg_rdata = dma_addr[15:0];
            4'd3:  reg_rdata = {11'd0, dma_addr[20:16]};
            4'd4:  reg_rdata = {dma_busy || dma_start, 15'd0};
            4'd5:  reg_rdata = map_lo;
            4'd6:  reg_rdata = map_hi;
            4'd8:  reg_rdata = debug;
            4'd9:  reg_rdata = ~crc[15:0];
            4'd10: reg_rdata = ~crc[31:16];
            4'd14: reg_rdata = ram_cfg;
            default: reg_rdata = '0;
        endcase
    end
endmodule
