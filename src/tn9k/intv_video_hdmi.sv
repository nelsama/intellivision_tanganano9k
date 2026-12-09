// Intellivision picture to HDMI 720x480p through a frame buffer.
//
// Write side (clk_sys, at ce_pix): the border window of Miasmark's
// pocket_video, 168 x 210 pixel clocks (playfield 160 x 192 at PF_X0 /
// PF_Y0 plus 4 / 4 / 9 / 9 border), one 4-bit STIC colour per pixel, in
// raster order. The STIC's 160th column is drawn black, as on the console.
// blank = 1 (machine in reset or not live) writes black.
//
// Read side (clk_pix, 27 MHz): 858 x 525 raster, 720 x 480 visible. The
// buffer is shown x4 wide and x2 tall: 672 x 420 at (24, 30). The two
// clocks are not locked (59.92 Hz in, 59.94 Hz out), so a frame is torn or
// repeated now and then; no double buffer, to save block RAM.
//
// To hdmi_tx (../fpga-6502-16k): h_cnt / v_cnt are this clock's counters;
// hs / vs / de / rgb come two clocks after them (frame-buffer read, then
// palette register), as hdmi_tx expects. Syncs are active low.
//
// Audio: hdmi_tx toggles audio_req once per 48 kHz sample; the latest
// machine sample is copied on clk_sys when the toggle arrives and stays
// stable until the next one.

`default_nettype none

module intv_video_hdmi #(
    parameter int PF_X0 = 37,
    parameter int PF_Y0 = 40
) (
    input  wire logic        clk_sys,
    input  wire logic        ce_pix,
    input  wire logic [8:0]  hcnt,
    input  wire logic [8:0]  vline,
    input  wire logic [3:0]  colour,
    input  wire logic        blank,
    input  wire logic [15:0] audio_in,
    input  wire logic        audio_stb,

    input  wire logic        clk_pix,
    output logic [9:0]       h_cnt,
    output logic [9:0]       v_cnt,
    output logic             hs,
    output logic             vs,
    output logic             de,
    output logic [23:0]      rgb,
    input  wire logic        audio_req,
    output logic [15:0]      audio_out
);
    localparam int FB_W = 168, FB_H = 210;
    localparam int BX0 = PF_X0 - 4, BY0 = PF_Y0 - 9;
    localparam int FB_WORDS = FB_W * FB_H;

    logic [3:0] fb [0:FB_WORDS-1];

    // ------------------------------------------------------------ write
    wire logic in_bx = hcnt >= 9'(BX0) && hcnt < 9'(BX0 + FB_W);
    wire logic in_by = vline >= 9'(BY0) && vline < 9'(BY0 + FB_H);
    wire logic first = hcnt == 9'(BX0) && vline == 9'(BY0);
    wire logic crop  = hcnt == 9'(PF_X0 + 159) && vline >= 9'(PF_Y0) && vline < 9'(PF_Y0 + 192);
    logic [15:0] wptr = '0;
    wire  logic [15:0] waddr = first ? 16'd0 : wptr;

    always_ff @(posedge clk_sys) begin
        if (ce_pix && in_bx && in_by) begin
            fb[waddr] <= blank || crop ? 4'd0 : colour;
            wptr      <= waddr + 16'd1;
        end
    end

    // ------------------------------------------------------------ raster
    localparam int H_VIS = 720, H_SYNC_ON = 736, H_SYNC_OFF = 797, H_TOT = 858;
    localparam int V_VIS = 480, V_SYNC_ON = 489, V_SYNC_OFF = 494, V_TOT = 525;
    localparam int X0 = 24, Y0 = 30;

    logic [9:0] h = '0, v = '0;
    logic [7:0] rx = '0;
    logic [1:0] sub = '0;
    logic [15:0] lb = '0;
    logic       vodd = 1'b0;

    always_ff @(posedge clk_pix) begin
        if (h == 10'(H_TOT - 1)) begin
            h <= '0;
            v <= v == 10'(V_TOT - 1) ? 10'd0 : v + 10'd1;
            if (v == 10'(Y0 - 1)) begin
                lb   <= '0;
                vodd <= 1'b0;
            end else if (v >= 10'(Y0) && v < 10'(Y0 + 2 * FB_H)) begin
                vodd <= ~vodd;
                if (vodd) lb <= lb + 16'(FB_W);
            end
        end else
            h <= h + 10'd1;

        if (h == 10'(X0 - 1)) begin
            rx  <= '0;
            sub <= '0;
        end else begin
            sub <= sub + 2'd1;
            if (sub == 2'd3) rx <= rx + 8'd1;
        end
    end

    wire logic win0 = h >= 10'(X0) && h < 10'(X0 + 4 * FB_W) && v >= 10'(Y0) && v < 10'(Y0 + 2 * FB_H);
    wire logic de0  = h < 10'(H_VIS) && v < 10'(V_VIS);
    wire logic hs0  = !(h >= 10'(H_SYNC_ON) && h <= 10'(H_SYNC_OFF));
    wire logic vs0  = !((v > 10'(V_SYNC_ON) || (v == 10'(V_SYNC_ON) && h >= 10'(H_SYNC_ON))) &&
                        (v <= 10'(V_SYNC_OFF) || (v == 10'(V_SYNC_OFF + 1) && h < 10'(H_SYNC_ON))));

    logic [3:0]  q;
    logic [23:0] pal;
    logic        win1 = 1'b0, de1 = 1'b0, hs1 = 1'b1, vs1 = 1'b1;

    always_ff @(posedge clk_pix) begin
        q <= fb[lb + 16'(rx)];
        {win1, de1, hs1, vs1} <= {win0, de0, hs0, vs0};
        rgb <= win1 ? pal : 24'd0;
        {de, hs, vs} <= {de1, hs1, vs1};
    end

    intv_palette palette (.idx(q), .rgb(pal));

    assign h_cnt = h;
    assign v_cnt = v;

    // ------------------------------------------------------------ audio
    logic [15:0] a_last = '0;
    logic [2:0]  aq_s = '0;
    initial audio_out = '0;

    always_ff @(posedge clk_sys) begin
        if (audio_stb) a_last <= audio_in;
        aq_s <= {aq_s[1:0], audio_req};
        if (aq_s[2] != aq_s[1]) audio_out <= a_last;
    end
endmodule
