// Bench for intv_tn9k_mem, intv_tn9k_rom and intv_tn9k_pad.
//
// The ROM module reads its contents from build/rom/*.hex (bash sim/miasmark.sh rom): the
// bench checks EXEC (BIOS in game mode, menu in menu mode), GROM and the cartridge
// tables against the files. A PSRAM model answers the m_* port after a few clocks.
// Memory: the machine starts in menu mode after the PSRAM's start-up time; SD registers,
// tables, sector buffer, DMA writes; `launch` starts a game (its pages read from the
// PSRAM, others do not answer), `menu_btn` returns to the menu, `reload` keeps the mode.
// Then the pad: pins and terminal characters (115200 8N1) against the controller codes.
`default_nettype none
`timescale 1ns / 1ps
`include "rom_cfg.vh"

module tb_tn9k_loader;
    logic clk = 1'b0;
    always #11.574 clk = ~clk;              // 43.2 MHz
    logic reset = 1'b1;
    int unsigned errors = 0;

    logic [15:0] psram [0:(1<<18)-1];

    // ------------------------------------------------------------ DUT: memory
    logic boot_done, menu_mode, menu_btn = 0, launch = 0, reload = 0;
    logic [31:0] launch_map = '0;
    logic cart_req = 0, cart_we = 0, cart_ack, cart_hit;
    logic [15:0] cart_addr = '0, cart_wdata = '0, cart_rdata;
    logic reg_we; logic [3:0] reg_addr; logic [15:0] reg_wdata, reg_rdata = 16'hBEEF;
    logic dma_req = 0, dma_ack; logic [20:0] dma_addr = '0; logic [15:0] dma_data = '0;
    logic [10:0] tab_addr; logic [15:0] tab_q;
    logic [3:0] dbg_st;
    logic [15:0] ram_cfg = '0;
    logic m_req, m_we, m_ack = 0; logic [20:0] m_waddr; logic [15:0] m_wdata, m_rdata = '0;

    intv_tn9k_mem dut (
        .clk(clk), .reset(reset), .reload(reload), .menu_btn(menu_btn), .launch(launch),
        .launch_map(launch_map), .boot_done(boot_done), .menu_mode(menu_mode), .dbg_st(dbg_st),
        .cart_req(cart_req), .cart_we(cart_we), .cart_addr(cart_addr), .cart_wdata(cart_wdata),
        .cart_ack(cart_ack), .cart_rdata(cart_rdata), .cart_hit(cart_hit),
        .reg_we(reg_we), .reg_addr(reg_addr), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata), .ram_cfg(ram_cfg),
        .dma_req(dma_req), .dma_addr(dma_addr), .dma_data(dma_data), .dma_ack(dma_ack),
        .tab_addr(tab_addr), .tab_q(tab_q),
        .m_req(m_req), .m_we(m_we), .m_waddr(m_waddr), .m_wdata(m_wdata),
        .m_ack(m_ack), .m_rdata(m_rdata));

    // ------------------------------------------------------------ DUT: ROMs
    logic [11:0] exec_addr = '0; logic [9:0] exec_q;
    logic [10:0] grom_addr = '0, vgrom_addr = '0; logic [7:0] grom_q, vgrom_q;
    intv_tn9k_rom rom (
        .clk(clk), .menu_mode(menu_mode), .exec_addr(exec_addr), .exec_q(exec_q),
        .grom_addr(grom_addr), .grom_q(grom_q), .vgrom_addr(vgrom_addr), .vgrom_q(vgrom_q),
        .tab_addr(tab_addr), .tab_q(tab_q));

    // ------------------------------------------------------------ PSRAM model
    logic        m_pend = 0, m_pwe;
    int          m_wait = 0;
    logic [20:0] m_pa;
    logic [15:0] m_pd;
    int unsigned n_wr = 0, n_rd = 0;
    always @(posedge clk) begin
        m_ack <= 1'b0;
        if (m_req) begin
            if (m_pend) begin $display("FAIL: PSRAM request while one is pending"); errors++; end
            m_pend <= 1; m_pwe <= m_we; m_pa <= m_waddr; m_pd <= m_wdata; m_wait <= 12;
        end else if (m_pend) begin
            if (m_wait != 0) m_wait <= m_wait - 1;
            else begin
                m_pend <= 0; m_ack <= 1'b1;
                if (m_pwe) begin psram[m_pa[17:0]] <= m_pd; n_wr++; end
                else begin m_rdata <= psram[m_pa[17:0]]; n_rd++; end
            end
        end
    end

    // register writes seen at the SD register port
    int unsigned n_reg_we = 0;
    logic [3:0]  last_reg_addr; logic [15:0] last_reg_wdata;
    always @(posedge clk) if (reg_we) begin n_reg_we++; last_reg_addr <= reg_addr; last_reg_wdata <= reg_wdata; end

    // ------------------------------------------------------------ DUT: pad
    logic up = 1, dn = 1, lf = 1, rt = 1, b1 = 1, b2 = 1, ken = 1, k1 = 1, rx = 1;
    logic [7:0] pad;
    logic rxo; logic [7:0] rxb; logic any;
    localparam int HOLD_MS = 2;             // short holds to keep the bench quick
    intv_tn9k_pad #(.CLK_HZ(43200000), .HOLD_MS(HOLD_MS)) ctl (
        .clk(clk), .up_n(up), .down_n(dn), .left_n(lf), .right_n(rt), .b1_n(b1), .b2_n(b2),
        .key_enter_n(ken), .key_1_n(k1), .uart_rx(rx), .pad(pad), .any(any), .rx_ok(rxo), .rx_byte(rxb));

    task automatic send(input logic [7:0] c);
        rx <= 0; repeat (375) @(posedge clk);
        for (int i = 0; i < 8; i++) begin rx <= c[i]; repeat (375) @(posedge clk); end
        rx <= 1; repeat (375) @(posedge clk);
    endtask

    task automatic expect_pad(input logic [7:0] code, input string what);
        repeat (8) @(posedge clk);
        if (pad !== ~code) begin
            $display("FAIL: %s: pad %h, want %h", what, pad, ~code); errors++;
        end else $display("  pad %-24s %h ok", what, pad);
    endtask

    task automatic cart_access(input logic [15:0] a, input logic we, input logic [15:0] d,
                               input logic hit, input logic [15:0] want, input string what);
        @(posedge clk); cart_addr <= a; cart_we <= we; cart_wdata <= d; cart_req <= 1;
        @(posedge clk); cart_req <= 0;
        for (int t = 0; !cart_ack; t++) begin
            if (t > 1000) begin $display("TB_LOADER FAIL: no cart_ack for %h", a); $finish; end
            @(posedge clk);
        end
        if (cart_hit !== hit || (hit && !we && cart_rdata !== want)) begin
            $display("FAIL: %s $%h: hit %b data %h, want hit %b data %h", what, a, cart_hit, cart_rdata, hit, want);
            errors++;
        end else $display("  %-22s $%h: hit %b data %h ok", what, a, cart_hit, cart_rdata);
        @(posedge clk);
    endtask

    task automatic wait_boot(input string what);
        for (int t = 0; !boot_done; t++) begin
            if (t > 100000) begin $display("TB_LOADER FAIL: no boot_done %s", what); errors++; return; end
            @(posedge clk);
        end
        repeat (4) @(posedge clk);
    endtask

    // the file contents
    logic [9:0]  bios_f [0:4095];
    logic [9:0]  menu_f [0:4095];
    logic [7:0]  grom_f [0:2047];
    logic [15:0] tab_f  [0:2047];

    task automatic check_exec(input logic want_menu);
        int bad = 0;
        for (int i = 0; i < 4096; i += 7) begin
            exec_addr <= 12'(i); repeat (3) @(posedge clk);
            if (exec_q !== (want_menu ? menu_f[i] : bios_f[i])) bad++;
        end
        if (bad != 0) begin $display("FAIL: EXEC reads differ (%0d)", bad); errors++; end
        else $display("  EXEC %s ok", want_menu ? "(menu)" : "(BIOS)");
    endtask

    initial begin
        $readmemh(`EXEC_BIOS_HEX, bios_f);
        $readmemh(`EXEC_MENU_HEX, menu_f);
        $readmemh(`GROM_HEX, grom_f);
        $readmemh(`TAB_HEX, tab_f);
        for (int i = 0; i < (1<<18); i++) psram[i] = 16'hDEAD;

        repeat (5) @(posedge clk);
        reset <= 0;
        wait_boot("power-up");
        if (menu_mode !== 1'b1) begin $display("FAIL: not in menu mode at power-up"); errors++; end

        // ROMs
        check_exec(1'b1);
        begin
            int bad = 0;
            for (int i = 0; i < 2048; i += 5) begin
                grom_addr <= 11'(i); vgrom_addr <= 11'(2047 - i); repeat (3) @(posedge clk);
                if (grom_q !== grom_f[i] || vgrom_q !== grom_f[2047 - i]) bad++;
            end
            if (bad != 0) begin $display("FAIL: GROM reads differ (%0d)", bad); errors++; end
            else $display("  GROM ok");
        end

        // menu mode: registers, tables, sector buffer
        cart_access(16'h4008, 0, 0, 1, 16'hBEEF, "SD register read");
        cart_access(16'h4008, 1, 16'h1234, 1, 0, "SD register write");
        repeat (6) @(posedge clk);
        if (n_reg_we != 1 || last_reg_addr !== 4'd8 || last_reg_wdata !== 16'h1234) begin
            $display("FAIL: register write pulse (%0d, %h, %h)", n_reg_we, last_reg_addr, last_reg_wdata); errors++;
        end
        cart_access(16'h5000, 0, 0, 1, tab_f[0], "table first");
        cart_access(16'h53FF, 0, 0, 1, tab_f['h3FF], "table CRC end");
        cart_access(16'h57FF, 0, 0, 1, tab_f['h7FF], "table last");
        cart_access(16'h5800, 0, 0, 0, 0, "past the tables");
        cart_access(16'h4FFF, 0, 0, 0, 0, "below the tables");
        cart_access(16'h6000, 0, 0, 1, 16'hDEAD, "sector buffer");
        cart_access(16'h7000, 0, 0, 0, 0, "past the buffer");
        cart_access(16'h6002, 1, 16'h5555, 0, 0, "write to the cart (dropped)");

        // a DMA word lands in the PSRAM and reads back through the buffer window
        dma_addr <= 21'h26001; dma_data <= 16'hCAFE; dma_req <= 1;
        for (int t = 0; !dma_ack; t++) begin
            if (t > 1000) begin $display("TB_LOADER FAIL: no dma_ack"); $finish; end
            @(posedge clk);
        end
        @(posedge clk); dma_req <= 0; repeat (4) @(posedge clk);
        if (psram['h26001] !== 16'hCAFE) begin $display("FAIL: DMA word"); errors++; end
        cart_access(16'h6001, 0, 0, 1, 16'hCAFE, "DMA word read back");

        // launch a game with pages $5000-$5FFF (bits 10, 11): the PSRAM at $010000 + A
        psram['h15000] = 16'h0098; psram['h15FFF] = 16'h02B7; psram['h16000] = 16'h1111;
        launch_map <= 32'h0000_0C00;
        ram_cfg <= 16'h8000 | 16'h0100 | 16'd26;       // 8-bit RAM, 1024 cells, page 26 ($D000)
        launch <= 1; @(posedge clk); launch <= 0;
        repeat (3) @(posedge clk);
        if (boot_done) begin $display("FAIL: boot_done stays high through a launch"); errors++; end
        wait_boot("launch");
        if (menu_mode !== 1'b0) begin $display("FAIL: still in menu mode after launch"); errors++; end
        check_exec(1'b0);
        cart_access(16'h5000, 0, 0, 1, 16'h0098, "game first");
        cart_access(16'h5FFF, 0, 0, 1, 16'h02B7, "game last");
        cart_access(16'h4FFF, 0, 0, 0, 0, "game below");
        cart_access(16'h6000, 0, 0, 0, 0, "game above");
        cart_access(16'h4008, 0, 0, 0, 0, "no SD registers in a game");
        cart_access(16'h5800, 1, 16'h1, 0, 0, "game write (dropped)");
        cart_access(16'hD005, 1, 16'h1234, 1, 0, "RAM write");
        cart_access(16'hD005, 0, 0, 1, 16'h0034, "RAM read back (8 bits wide)");
        cart_access(16'hD405, 0, 0, 1, 16'h0034, "RAM mirror (1024 cells)");
        cart_access(16'hD006, 0, 0, 1, 16'h0000, "RAM other cell");
        cart_access(16'hD800, 0, 0, 0, 0, "above the RAM page");

        // reload keeps the mode; the menu button goes back
        reload <= 1; @(posedge clk); reload <= 0; repeat (3) @(posedge clk);
        wait_boot("reload");
        if (menu_mode !== 1'b0) begin $display("FAIL: reload changed the mode"); errors++; end
        cart_access(16'h5000, 0, 0, 1, 16'h0098, "game after reload");
        menu_btn <= 1; @(posedge clk); menu_btn <= 0; repeat (3) @(posedge clk);
        wait_boot("menu button");
        if (menu_mode !== 1'b1) begin $display("FAIL: the menu button did not return to the menu"); errors++; end
        check_exec(1'b1);
        cart_access(16'h6001, 0, 0, 1, 16'hCAFE, "buffer kept");
        cart_access(16'hD005, 0, 0, 0, 0, "no game RAM in the menu");

        // pad pins
        expect_pad(8'h00, "nothing");
        up <= 0; rt <= 0; expect_pad(8'h16, "up+right (NE)");
        b1 <= 0;           expect_pad(8'hB6, "NE + I (top)");
        up <= 1; rt <= 1; b1 <= 1; lf <= 0; dn <= 0; expect_pad(8'h19, "down+left (SW)");
        up <= 0;           expect_pad(8'h08, "up+down+left (W)");
        up <= 1; dn <= 1; lf <= 1; b2 <= 0; expect_pad(8'h60, "II (lower left)");
        b2 <= 1; ken <= 0; expect_pad(8'h28, "console Enter");
        ken <= 1; k1 <= 0;  expect_pad(8'h81, "S2 (keypad 1)");
        k1 <= 1;            expect_pad(8'h00, "released");

        // terminal
        send("5");          expect_pad(8'h42, "uart '5'");
        repeat (43200 * HOLD_MS + 100) @(posedge clk);
        expect_pad(8'h00, "uart key released");
        // a line-mode terminal sends "1" and CR LF at once: the 1 keeps its time, Enter follows
        send("1"); send(8'h0D); send(8'h0A);
        expect_pad(8'h81, "uart '1' then CR LF: 1");
        repeat (43200 * HOLD_MS / 2) @(posedge clk);
        expect_pad(8'h81, "  ... still 1 half-way");
        repeat (43200 * HOLD_MS / 2 + 200) @(posedge clk);
        expect_pad(8'h28, "  ... then Enter");
        repeat (43200 * HOLD_MS + 200) @(posedge clk);
        expect_pad(8'h00, "  ... then nothing");
        send(8'h0D);        expect_pad(8'h28, "uart Enter");
        repeat (43200 * HOLD_MS + 200) @(posedge clk);
        send(8'h7F);        expect_pad(8'h88, "uart Del (Clear)");
        repeat (43200 * HOLD_MS + 100) @(posedge clk);
        send(8'h1B); send("["); send("A"); expect_pad(8'h04, "uart ESC [ A (N)");
        send("x");          expect_pad(8'hC4, "uart 'x' + N");
        repeat (43200 * HOLD_MS + 100) @(posedge clk);
        send("d");          expect_pad(8'h02, "uart 'd' (E)");

        $display("%0d errors", errors);
        if (errors == 0) $display("TB_LOADER pass");
        else $display("TB_LOADER FAIL");
        $finish;
    end
endmodule
