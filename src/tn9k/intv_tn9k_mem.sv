// Cartridge port, SD registers and PSRAM for the Tang Nano 9K.
//
// The BIOS and the menu program are in block RAM (intv_tn9k_rom), so there is nothing
// to load at power-up: after the PSRAM's start-up time the machine runs the MENU (EXEC
// slot = the menu program). The cartridge port answers what the CPU asks at the latch
// of every address (the bus waits for cart_ack, within 96 clk):
//
//   menu mode   CPU $4000-$400F   the SD registers (intv_tn9k_sd; a read answers with
//                                 reg_rdata, a write pulses reg_we)
//               CPU $5000-$57FF   the cartridge tables (block RAM, intv_tn9k_rom)
//               CPU $6000-$6FFF   the sector buffer, PSRAM word $026000 + A - $6000
//   game mode   the pages of game_map (bit n: CPU $n800-$nFFF), PSRAM word $010000 + A
//
// The menu fills the game's pages through the DMA port (the SD block streamer writes
// words into the PSRAM) and starts the game with `launch` + `launch_map`: the machine
// is reset, game_map is set and the BIOS's EXEC runs. `menu_btn` goes back to the menu,
// `reload` restarts what runs. A PSRAM word write comes from the streamer only when no
// cartridge read is waiting.
//
// PSRAM word addresses are 21 bits (m_waddr), 16-bit words.
//
// SPDX-License-Identifier: MIT

`default_nettype none

module intv_tn9k_mem (
    input  wire logic        clk,
    input  wire logic        reset,
    input  wire logic        reload,         // S1: boot again, same mode
    input  wire logic        menu_btn,       // back to the menu
    input  wire logic        launch,         // the menu starts the game
    input  wire logic [31:0] launch_map,
    output logic             boot_done,      // the machine may run
    output logic             menu_mode,
    output logic [3:0]       dbg_st,         // state (enum order below)

    input  wire logic        cart_req,
    input  wire logic        cart_we,
    input  wire logic [15:0] cart_addr,
    input  wire logic [15:0] cart_wdata,
    output logic             cart_ack,
    output logic [15:0]      cart_rdata,
    output logic             cart_hit,

    output logic             reg_we,         // SD registers
    output logic [3:0]       reg_addr,
    output logic [15:0]      reg_wdata,
    input  wire logic [15:0] reg_rdata,
    input  wire logic [15:0] ram_cfg,        // the game's cartridge RAM, latched at launch

    input  wire logic        dma_req,        // block streamer: write one word
    input  wire logic [20:0] dma_addr,
    input  wire logic [15:0] dma_data,
    output logic             dma_ack,

    output logic [10:0]      tab_addr,       // the cartridge tables (intv_tn9k_rom)
    input  wire logic [15:0] tab_q,

    output logic             m_req,
    output logic             m_we,
    output logic [20:0]      m_waddr,
    output logic [15:0]      m_wdata,
    input  wire logic        m_ack,
    input  wire logic [15:0] m_rdata
);
    localparam logic [31:0] MENU_MAP = 32'h0000_3000;      // $6000-$6FFF

    typedef enum logic [3:0] {
        S_WAIT, S_RUN, S_CART_WAIT, S_DMA_WAIT, S_TAB, S_TAB2, S_RELOAD, S_RAM, S_RAM2
    } st_t;
    st_t         st = S_WAIT;
    logic [8:0]  cnt = '0;
    logic [31:0] game_map = '0;
    logic        ready = 1'b0;       // the PSRAM's start-up time has passed
    logic        outst = 1'b0;       // a PSRAM request is in flight

    // cartridge request latch
    logic        cp_req = 1'b0, cp_we = 1'b0;
    logic [15:0] cp_addr = '0, cp_wdata = '0;

    // cartridge RAM, 8 bits wide (2048 cells at most): one page of the game's map
    logic [15:0] game_ram = '0;      // ram_cfg at launch: bit 15 on, 10:8 shift, 4:0 page
    logic [7:0]  cram [0:2047];
    logic [7:0]  cram_q = '0;
    wire  [10:0] cram_a = cp_addr[10:0] & (11'd2047 >> game_ram[10:8]);
    wire         in_ram = !menu_mode && game_ram[15] && cp_addr[15:11] == game_ram[4:0];

    initial begin
        boot_done = 1'b0; menu_mode = 1'b1;
        cart_ack = 1'b0; cart_rdata = 16'hFFFF; cart_hit = 1'b0;
        reg_we = 1'b0; dma_ack = 1'b0;
        m_req = 1'b0; m_we = 1'b0; m_waddr = '0; m_wdata = '0;
    end

    assign dbg_st    = st;
    assign reg_addr  = cp_addr[3:0];
    assign reg_wdata = cp_wdata;
    assign tab_addr  = cp_addr[10:0];

    wire        in_regs = menu_mode && cp_addr[15:4] == 12'h400;
    wire        in_tab  = menu_mode && cp_addr[15:11] == 5'b01010;
    wire [31:0] cur_map = menu_mode ? MENU_MAP : game_map;
    wire [4:0]  cart_hi = menu_mode ? 5'h02 : 5'h01;

    always_ff @(posedge clk) begin
        cram_q   <= cram[cram_a];
        m_req    <= 1'b0;
        cart_ack <= 1'b0;
        reg_we   <= 1'b0;
        dma_ack  <= 1'b0;

        if (m_req)      outst <= 1'b1;
        else if (m_ack) outst <= 1'b0;
        if (cart_req) begin
            cp_req   <= 1'b1;
            cp_we    <= cart_we;
            cp_addr  <= cart_addr;
            cp_wdata <= cart_wdata;
        end

        if (reset) begin
            st        <= S_WAIT;
            cnt       <= '0;
            boot_done <= 1'b0;
            ready     <= 1'b0;
            menu_mode <= 1'b1;
            cp_req    <= 1'b0;
        end else if ((reload || menu_btn || launch) && ready) begin
            if (launch) begin
                game_map  <= launch_map;
                game_ram  <= ram_cfg;
                menu_mode <= 1'b0;
            end else if (menu_btn)
                menu_mode <= 1'b1;
            boot_done <= 1'b0;
            cp_req    <= 1'b0;
            cnt       <= '0;
            st        <= S_RELOAD;
        end else begin
            unique case (st)
                // the PSRAM crossing ignores requests for 255 clk_mem after lock
                S_WAIT: begin
                    cnt <= cnt + 9'd1;
                    if (&cnt) begin
                        ready     <= 1'b1;
                        boot_done <= 1'b1;
                        st        <= S_RUN;
                    end
                end
                // let a PSRAM request in flight end, then hold the machine in reset
                // long enough for the EXEC to switch (block RAM mux) and the bus to settle
                S_RELOAD: begin
                    if (!outst && !m_req) cnt <= cnt + 9'd1;
                    if (cnt == 9'd63) begin
                        boot_done <= 1'b1;
                        st        <= S_RUN;
                    end
                end
                S_RUN:
                    if (cp_req) begin
                        cp_req <= 1'b0;
                        if (in_regs) begin
                            cart_ack   <= 1'b1;
                            cart_hit   <= 1'b1;
                            cart_rdata <= reg_rdata;
                            reg_we     <= cp_we;
                        end else if (in_ram) begin
                            if (cp_we) begin
                                cram[cram_a] <= cp_wdata[7:0];
                                cart_ack     <= 1'b1;
                                cart_hit     <= 1'b1;
                                cart_rdata   <= 16'hFFFF;
                            end else
                                st <= S_RAM;
                        end else if (in_tab && !cp_we) begin
                            st <= S_TAB;
                        end else if (!cp_we && cur_map[cp_addr[15:11]]) begin
                            m_req   <= 1'b1;
                            m_we    <= 1'b0;
                            m_waddr <= {cart_hi, cp_addr};
                            st      <= S_CART_WAIT;
                        end else begin
                            cart_ack   <= 1'b1;
                            cart_hit   <= 1'b0;
                            cart_rdata <= 16'hFFFF;
                        end
                    end else if (dma_req && !dma_ack) begin
                        m_req   <= 1'b1;
                        m_we    <= 1'b1;
                        m_waddr <= dma_addr;
                        m_wdata <= dma_data;
                        st      <= S_DMA_WAIT;
                    end
                S_RAM:  st <= S_RAM2;                // the RAM's word is read one clock after the address
                S_RAM2: begin
                    cart_ack   <= 1'b1;
                    cart_hit   <= 1'b1;
                    cart_rdata <= {8'h00, cram_q};
                    st         <= S_RUN;
                end
                S_TAB:  st <= S_TAB2;                // the table word is read one clock after the address
                S_TAB2: begin
                    cart_ack   <= 1'b1;
                    cart_hit   <= 1'b1;
                    cart_rdata <= tab_q;
                    st         <= S_RUN;
                end
                S_CART_WAIT:
                    if (m_ack) begin
                        cart_ack   <= 1'b1;
                        cart_hit   <= 1'b1;
                        cart_rdata <= m_rdata;
                        st         <= S_RUN;
                    end
                S_DMA_WAIT:
                    if (m_ack) begin
                        dma_ack <= 1'b1;
                        st      <= S_RUN;
                    end
                default: st <= S_RUN;
            endcase
        end
    end
endmodule

`default_nettype wire
