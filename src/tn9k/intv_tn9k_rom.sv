// The console's ROMs and the menu's, in block RAM, filled by the bitstream:
//   EXEC (BIOS)  4,096 x 10   CPU $1000-$1FFF in game mode
//   EXEC (menu)  4,096 x 10   the same slot in menu mode (our own program)
//   GROM         2,048 x 8    CPU and STIC $3000-$37FF (font and shapes)
//   TAB          2,048 x 16   the menu's cartridge tables, CPU $5000-$57FF in menu mode
// The contents come from `$readmemh` files made by tools/make_rom_hex.py from the
// user's own bios/exec.bin and bios/grom.bin: they are not in the repository, and a
// bitstream built with them is not to be shared. Each read port has one clock of latency.
//
// SPDX-License-Identifier: MIT

`default_nettype none
`include "rom_cfg.vh"

module intv_tn9k_rom (
    input  wire logic        clk,
    input  wire logic        menu_mode,
    input  wire logic [11:0] exec_addr,
    output logic      [9:0]  exec_q,
    input  wire logic [10:0] grom_addr,
    output logic      [7:0]  grom_q,
    input  wire logic [10:0] vgrom_addr,
    output logic      [7:0]  vgrom_q,
    input  wire logic [10:0] tab_addr,
    output logic      [15:0] tab_q
);
    logic [9:0]  bios_mem [4096];
    logic [9:0]  menu_mem [4096];
    logic [7:0]  grom_mem [2048];
    logic [15:0] tab_mem  [2048];

    initial begin
        $readmemh(`EXEC_BIOS_HEX, bios_mem);
        $readmemh(`EXEC_MENU_HEX, menu_mem);
        $readmemh(`GROM_HEX, grom_mem);
        $readmemh(`TAB_HEX, tab_mem);
    end

    logic [9:0] bios_q, menu_q;
    logic       sel_menu = 1'b0;
    always_ff @(posedge clk) begin
        bios_q   <= bios_mem[exec_addr];
        menu_q   <= menu_mem[exec_addr];
        sel_menu <= menu_mode;
    end
    assign exec_q = sel_menu ? menu_q : bios_q;

    always_ff @(posedge clk) grom_q  <= grom_mem[grom_addr];
    always_ff @(posedge clk) vgrom_q <= grom_mem[vgrom_addr];
    always_ff @(posedge clk) tab_q   <= tab_mem[tab_addr];
endmodule

`default_nettype wire
