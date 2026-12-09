// Intellivision for the Tang Nano 9K: top level (first integration).
//
//   Miasmark's machine (MIT; ../ref/openFPGA-Intellivision): intv_timing,
//   intv_machine with the ECS, Intellivoice, JLP, tape, TutorVision and save
//   states tied off, intv_tn9k_rom (BIOS, menu program, GROM and the cartridge
//   tables in block RAM, from the user's own BIOS files), intv_palette.
//   PSRAM: one die through intv_psram_xing / psram_burst (Apache-2.0).
//   HDMI 720x480p with audio: hdmi_tx / hdmi_phy from ../fpga-6502-16k.
//
// Loading: nothing to load at power-up. The machine starts in the menu, a CP1610
// program (menu/menu.asm) that reads the SD card through intv_tn9k_sd, streams the
// chosen game into the PSRAM and starts it (see docs/plan.md).
//
// Buttons: S1 (reset_n) restarts what runs; the console's menu button
// (btn_menu_n) goes back to the menu. S2 is keypad 1, the console's other
// button keypad Enter. Pad and terminal: intv_tn9k_pad; both hand
// controllers read the same (any 1-player game finds it).
//
// UART: a keyboard monitor (intv_tn9k_console), see
// docs/prueba_en_placa.md.
//
// LEDs (low = on): 0 PLL locked, 2 menu mode, 3 the machine runs, 4 heartbeat,
// 5 a control is pressed.

`default_nettype none

module intv_tn9k_top (
    input  wire logic        clk27,
    input  wire logic        reset_n,          // S1, low when pressed
    input  wire logic        btn_n,            // S2, low when pressed: keypad 1
    input  wire logic        btn_menu_n,       // console button: reset / menu
    input  wire logic        btn_enter_n,      // console button: keypad Enter
    input  wire logic        joy_up, joy_down, joy_left, joy_right,
    input  wire logic        joy_fire, joy_btn2,   // pad I, II (low when pressed)
    input  wire logic        uart_rx,
    output logic             uart_tx,          // help text and echo, 115200 8N1
    output logic [5:0]       led_n,

    output logic             sd_sck,
    output logic             sd_mosi,
    output logic             sd_cs_n,
    input  wire logic        sd_miso,

    output logic             tmds_ck_p, tmds_ck_n,
    output logic             tmds_c0_p, tmds_c0_n,
    output logic             tmds_c1_p, tmds_c1_n,
    output logic             tmds_c2_p, tmds_c2_n,

    // embedded PSRAM (dedicated pins, these names are fixed)
    output logic [1:0]       O_psram_ck,
    output logic [1:0]       O_psram_ck_n,
    inout  wire  [1:0]       IO_psram_rwds,
    inout  wire  [15:0]      IO_psram_dq,
    output logic [1:0]       O_psram_reset_n,
    output logic [1:0]       O_psram_cs_n
);
    // ---------------------------------------------------------- clocks
    logic clk_mem, clk_mem_p, clk_sys, lock, clk_pix;

    tn9k_pll_sys pll (.clk27(clk27), .clk_mem(clk_mem), .clk_mem_p(clk_mem_p),
                      .clk_sys(clk_sys), .lock(lock));

    // ---------------------------------------------------------- resets (clk_sys)
    logic [1:0] lk_s = '0;
    logic [2:0] btn_s = '1;
    logic [2:0] menu_s = '1;
    logic       timing_reset = 1'b1;
    logic       reload = 1'b0, menu_btn = 1'b0;

    always_ff @(posedge clk_sys) begin
        lk_s  <= {lk_s[0], lock};
        btn_s <= {btn_s[1:0], reset_n};
        menu_s <= {menu_s[1:0], btn_menu_n};
        timing_reset <= !lk_s[1];
        reload   <= btn_s[2] && !btn_s[1];                 // S1 pressed
        menu_btn <= menu_s[2] && !menu_s[1];               // menu button pressed
    end

    // ---------------------------------------------------------- timing
    logic       ce_pix, live, ce_stic, ce_psg, ce_cpu;
    logic [8:0] hcnt, vcnt, vline;

    intv_timing #(.FREEZE(1'b0)) timing (
        .clk(clk_sys), .reset(timing_reset), .run(1'b1),
        .ce_pix(ce_pix), .hcnt(hcnt), .vcnt(vcnt), .vline(vline),
        .live(live), .ce_stic(ce_stic), .ce_psg(ce_psg), .ce_cpu(ce_cpu),
        .ss_addr(16'd0), .ss_we(1'b0), .ss_wdata(32'd0), .ss_rdata());

    // ---------------------------------------------------------- memory
    logic        boot_done;
    logic [3:0]  dbg_st;
    logic        menu_mode, launch;
    logic [31:0] launch_map;
    logic [15:0] sd_debug;
    logic        reg_we, dma_req, dma_ack;
    logic [3:0]  reg_addr;
    logic [15:0] reg_wdata, reg_rdata, dma_data;
    logic [20:0] dma_addr;
    logic        cart_req, cart_we, cart_ack, cart_hit;
    logic [15:0] cart_addr, cart_wdata, cart_rdata;
    logic [10:0] tab_addr;
    logic [15:0] tab_q;
    logic        m_req, m_we, m_ack;
    logic [20:0] m_waddr;
    logic [15:0] m_wdata, m_rdata;

    logic [15:0] ram_cfg;
    intv_tn9k_mem mem (
        .clk(clk_sys), .reset(timing_reset), .reload(reload), .menu_btn(menu_btn),
        .launch(launch), .launch_map(launch_map), .boot_done(boot_done),
        .menu_mode(menu_mode), .dbg_st(dbg_st),
        .cart_req(cart_req), .cart_we(cart_we), .cart_addr(cart_addr), .cart_wdata(cart_wdata),
        .cart_ack(cart_ack), .cart_rdata(cart_rdata), .cart_hit(cart_hit),
        .reg_we(reg_we), .reg_addr(reg_addr), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata), .ram_cfg(ram_cfg),
        .dma_req(dma_req), .dma_addr(dma_addr), .dma_data(dma_data), .dma_ack(dma_ack),
        .tab_addr(tab_addr), .tab_q(tab_q),
        .m_req(m_req), .m_we(m_we), .m_waddr(m_waddr), .m_wdata(m_wdata),
        .m_ack(m_ack), .m_rdata(m_rdata));

    // the SD card: only the menu uses it (the game runs with it idle)
    intv_tn9k_sd sd (
        .clk(clk_sys), .reset(!menu_mode || !boot_done),
        .reg_we(reg_we), .reg_addr(reg_addr), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata),
        .launch(launch), .launch_map(launch_map), .debug(sd_debug), .ram_cfg(ram_cfg),
        .dma_req(dma_req), .dma_addr(dma_addr), .dma_data(dma_data), .dma_ack(dma_ack),
        .sd_sck(sd_sck), .sd_mosi(sd_mosi), .sd_cs_n(sd_cs_n), .sd_miso(sd_miso));

    intv_psram_xing #(.FREQ(86400000)) psram (
        .clk_sys(clk_sys), .req(m_req), .we(m_we), .waddr(m_waddr), .wdata(m_wdata),
        .ack(m_ack), .rdata(m_rdata),
        .clk_mem(clk_mem), .clk_mem_p(clk_mem_p), .lock(lock),
        .psram_ck(O_psram_ck[0]), .psram_cs_n(O_psram_cs_n[0]),
        .psram_rwds(IO_psram_rwds[0]), .psram_dq(IO_psram_dq[7:0]));

    // second die unused
    assign O_psram_ck[1]   = 1'b0;
    assign O_psram_cs_n[1] = 1'b1;
    assign IO_psram_rwds[1] = 1'bz;
    assign IO_psram_dq[15:8] = 8'hzz;
    assign O_psram_ck_n    = 2'b00;
    assign O_psram_reset_n = {lock, lock};

    logic [11:0] exec_addr;
    logic [9:0]  exec_q;
    logic [10:0] grom_addr, vgrom_addr;
    logic [7:0]  grom_q, vgrom_q;

    intv_tn9k_rom rom (
        .clk(clk_sys), .menu_mode(menu_mode), .exec_addr(exec_addr), .exec_q(exec_q),
        .grom_addr(grom_addr), .grom_q(grom_q), .vgrom_addr(vgrom_addr), .vgrom_q(vgrom_q),
        .tab_addr(tab_addr), .tab_q(tab_q));

    // ---------------------------------------------------------- controls
    logic [7:0]  pad;
    logic        pad_any, rx_ok;
    logic [7:0]  rx_byte;

    intv_tn9k_pad #(.CLK_HZ(43200000)) ctl (
        .clk(clk_sys), .up_n(joy_up), .down_n(joy_down), .left_n(joy_left), .right_n(joy_right),
        .b1_n(joy_fire), .b2_n(joy_btn2), .key_enter_n(btn_enter_n), .key_1_n(btn_n),
        .uart_rx(uart_rx), .pad(pad), .any(pad_any), .rx_ok(rx_ok), .rx_byte(rx_byte));

    logic [24:0] beat = '0;
    always_ff @(posedge clk_sys) begin
        beat  <= beat + 25'd1;
        led_n <= ~{pad_any, beat[24], boot_done, menu_mode, 1'b0, lk_s[1]};
    end

    // ---------------------------------------------------------- machine
    logic        machine_reset = 1'b1;
    logic [15:0] m_din, m_addr;
    logic [3:0]  colour;
    logic [15:0] audio;
    logic        audio_stb;

    always_ff @(posedge clk_sys)
        machine_reset <= timing_reset || !boot_done;

    // Which hand controller gets the keys: "c" on the UART cycles both, left only, right
    // only (games that ask each player to pick, like Auto Racing's cars, refuse two
    // players choosing the same, and both hands read the same keys). The menu always
    // reads both; going back to it puts "both" back.
    logic [1:0] ctl_sel = '0;
    logic       ctl_note = 1'b0;                     // one clock after ctl_sel changes
    always_ff @(posedge clk_sys) begin
        ctl_note <= rx_ok && rx_byte == "c" && !menu_mode;
        if (menu_mode)                           ctl_sel <= 2'd0;
        else if (rx_ok && rx_byte == "c")        ctl_sel <= ctl_sel == 2'd2 ? 2'd0 : ctl_sel + 2'd1;
    end
    // Enter alone ($28, low = pressed) always reaches both hands: a game that wants each
    // player to confirm (Auto Racing's cars) then starts without going back to "both".
    wire       enter_only = pad == 8'hD7;
    wire [7:0] pad_r_i = (menu_mode || ctl_sel != 2'd1 || enter_only) ? pad : 8'hFF;
    wire [7:0] pad_l_i = (menu_mode || ctl_sel != 2'd2 || enter_only) ? pad : 8'hFF;

    intv_machine machine (
        .clk(clk_sys), .mreset(machine_reset), .ce(ce_cpu), .ce_pix(ce_stic), .live(live),
        .hcnt(hcnt), .vcnt(vcnt),
        .cfg_hlt_imm(1'b0), .cfg_sdbd_r6_mame(1'b0), .busrq_en(1'b1),
        .tv(2'd0), .tv_bq(1'b0),
        .pad_r(pad_r_i), .pad_l(pad_l_i),
        .ecs_pa(8'hFF), .ecs_pb(8'hFF), .ecs_mode(2'd0), .ecs_keys(64'd0), .ecs_synth(1'b0),
        .tape_instant(1'b0), .tape_choose(3'd0),
        .tl_go(), .tl_k(), .tl_n(), .ecs_on(), .ecs_full(), .ecs_pg(),
        .voice_mode(1'b0), .voice_dac7(1'b0), .voice_level(3'd0), .ecs_level(3'd0),
        .voice_on(), .voice_busy(), .voice_late(), .ivoice_addr(), .ivoice_q(8'd0),
        .jlp_mode(2'd0), .jlp_sect(5'd0), .jlp_on(), .jlp_busy(), .jlp_eng_busy(),
        .jm_req(), .jm_we(), .jm_addr(), .jm_wdata(), .jm_ack(1'b0), .jm_rdata(16'd0),
        .jlp_fl_clr(1'b0), .jlp_nv_addr(14'd0), .jlp_nv_we(1'b0), .jlp_nv_wdata(16'd0), .jlp_nv_q(),
        .tape_clr(1'b0), .tape_walk(1'b0), .tape_nv_addr(14'd0), .tape_nv_we(1'b0),
        .tape_nv_wdata(8'd0), .tape_nv_q(), .tape_busy(),
        .cart_req(cart_req), .cart_we(cart_we), .cart_addr(cart_addr), .cart_wdata(cart_wdata),
        .cart_ack(cart_ack), .cart_rdata(cart_rdata), .cart_hit(cart_hit),
        .exec_addr(exec_addr), .exec_q(exec_q), .wbx_q(10'd0),
        .grom_addr(grom_addr), .grom_q(grom_q), .vgrom_addr(vgrom_addr), .vgrom_q(vgrom_q),
        .colour(colour), .audio(audio), .audio_stb(audio_stb),
        .phase(), .dout(), .din(m_din), .addr(m_addr), .fetch(), .hold(), .halted(),
        .ss_en(1'b0), .ss_addr(16'd0), .ss_we(1'b0), .ss_wdata(32'd0), .ss_rdata());

    // ---------------------------------------------------------- UART console
    // A help text at start (and on "?") and the echo of the typed keys.
    logic [9:0] h_cnt, v_cnt;
    intv_tn9k_console #(
        .LEN(188), .CLKS_PER_BIT(375),
        .TPL("|INTELLIVISION TN9K - TECLADO UART|0-9 teclado, Enter, Del = Clear|w a s d o flechas = disco|espacio, z, x = botones laterales|c = mando: ambos, izq., der. (elegir coche)|? = este texto|> ")
    ) console (
        .clk(clk_sys), .rx_valid(rx_ok), .rx_data(rx_byte), .note(ctl_note), .mode(ctl_sel), .tx(uart_tx));

    // ---------------------------------------------------------- video / audio
    logic        hs, vs, de, audio_req;
    logic [23:0] rgb;
    logic [15:0] hdmi_audio;
    logic [9:0]  q0, q1, q2;

    intv_video_hdmi video (
        .clk_sys(clk_sys), .ce_pix(ce_pix), .hcnt(hcnt), .vline(vline), .colour(colour),
        .blank(machine_reset || !live), .audio_in(audio), .audio_stb(audio_stb),
        .clk_pix(clk_pix), .h_cnt(h_cnt), .v_cnt(v_cnt), .hs(hs), .vs(vs), .de(de), .rgb(rgb),
        .audio_req(audio_req), .audio_out(hdmi_audio));

    hdmi_tx tx (
        .clk(clk_pix), .h_cnt(h_cnt), .v_cnt(v_cnt), .hs(hs), .vs(vs), .de(de), .rgb(rgb),
        .audio_req(audio_req), .audio(hdmi_audio), .q0(q0), .q1(q1), .q2(q2));

    hdmi_phy phy (
        .clk_27(clk27), .clk_pixel(clk_pix), .q0(q0), .q1(q1), .q2(q2),
        .tmds_c0_p(tmds_c0_p), .tmds_c0_n(tmds_c0_n),
        .tmds_c1_p(tmds_c1_p), .tmds_c1_n(tmds_c1_n),
        .tmds_c2_p(tmds_c2_p), .tmds_c2_n(tmds_c2_n),
        .tmds_ck_p(tmds_ck_p), .tmds_ck_n(tmds_ck_n));
endmodule
