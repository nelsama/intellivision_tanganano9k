// Hand controller for the Tang Nano 9K: the PC Engine project's pad
// (../NEC-PCENGINE_tangnano9k: 4 directions, buttons I / II) and a serial
// terminal (115200 8N1 on the board's USB UART, as ../c64-Tangnano9k), as
// the byte the AY-3-8914 reads for one hand controller (active low, $FF =
// nothing pressed; codes from Miasmark tools/intv_input.py, which follow
// MAME intv.cpp).
//
// Pad:   directions = disc (8 of its 16 directions), I = top side action,
//        II = lower left side action, key_enter = Enter, key_1 = keypad 1.
// Terminal (each character holds its key HOLD_MS; the terminal's key
//        repeat keeps it held; a different key that arrives meanwhile waits its
//        turn, so "1" followed by Enter, as a line-mode terminal sends it, still
//        gives the game a full "1"):
//        0-9 keypad, Enter keypad Enter, Backspace / Del keypad Clear,
//        space top action, z lower left, x lower right,
//        w a s d or the cursor keys (ESC [ A-D) disc N W S E.
// Opposite directions cancel. Codes of keys held together are ORed, as
// the controller's wires are.

`default_nettype none

module intv_tn9k_pad #(
    parameter int CLK_HZ  = 43200000,
    parameter int BAUD    = 115200,
    parameter int HOLD_MS = 100
) (
    input  wire logic       clk,
    input  wire logic       up_n, down_n, left_n, right_n,
    input  wire logic       b1_n, b2_n,               // I, II
    input  wire logic       key_enter_n, key_1_n,
    input  wire logic       uart_rx,
    output logic [7:0]      pad,                      // to intv_machine (active low)
    output logic            any,                      // something is pressed
    output logic            rx_ok,                    // a byte arrived on the UART
    output logic [7:0]      rx_byte                   // (for the console's echo)
);
    // ------------------------------------------------------------ pad pins
    logic [7:0] s0 = '1, s1 = '1;
    always_ff @(posedge clk) begin
        s0 <= {up_n, down_n, left_n, right_n, b1_n, b2_n, key_enter_n, key_1_n};
        s1 <= s0;
    end
    wire j_u = !s1[7], j_d = !s1[6], j_l = !s1[5], j_r = !s1[4];
    wire j_b1 = !s1[3], j_b2 = !s1[2], j_en = !s1[1], j_k1 = !s1[0];

    // ------------------------------------------------------------ UART receiver
    localparam int DIV = CLK_HZ / BAUD;
    logic [2:0]  rx_s = '1;
    logic        rx_busy = 1'b0;
    logic [15:0] rx_cnt = '0;
    logic [3:0]  rx_bit = '0;
    logic [7:0]  rx_sh = '0;
    logic        rx_valid = 1'b0;
    logic [7:0]  rx_data = '0;

    always_ff @(posedge clk) begin
        rx_s     <= {rx_s[1:0], uart_rx};
        rx_valid <= 1'b0;
        if (!rx_busy) begin
            if (!rx_s[2]) begin                       // start bit
                rx_busy <= 1'b1;
                rx_cnt  <= 16'(DIV / 2);
                rx_bit  <= '0;
            end
        end else if (rx_cnt != 0)
            rx_cnt <= rx_cnt - 16'd1;
        else begin
            rx_cnt <= 16'(DIV - 1);
            rx_bit <= rx_bit + 4'd1;
            if (rx_bit == 4'd0) begin
                if (rx_s[2]) rx_busy <= 1'b0;         // a glitch, not a start bit
            end else if (rx_bit <= 4'd8)
                rx_sh <= {rx_s[2], rx_sh[7:1]};       // LSB first
            else begin                                // stop bit
                rx_busy <= 1'b0;
                if (rx_s[2]) begin
                    rx_valid <= 1'b1;
                    rx_data  <= rx_sh;
                end
            end
        end
    end

    assign rx_ok = rx_valid;
    assign rx_byte = rx_data;

    // ------------------------------------------------------------ terminal keys
    localparam int HOLD = CLK_HZ / 1000 * HOLD_MS;
    logic [1:0]  esc = '0;                            // 1: ESC seen, 2: ESC [ seen
    logic [7:0]  t_key = '0;                          // keypad / side code
    logic [3:0]  t_dir = '0;                          // u d l r
    logic [22:0] t_key_tm = '0, t_dir_tm = '0;
    logic [7:0]  q_key = '0;                          // the next keypad / side code, waiting
    logic        q_have = 1'b0;

    function automatic logic [7:0] key_code(input logic [7:0] c);
        unique case (c)
            "1": key_code = 8'h81;  "2": key_code = 8'h41;  "3": key_code = 8'h21;
            "4": key_code = 8'h82;  "5": key_code = 8'h42;  "6": key_code = 8'h22;
            "7": key_code = 8'h84;  "8": key_code = 8'h44;  "9": key_code = 8'h24;
            "0": key_code = 8'h48;
            8'h0D, 8'h0A: key_code = 8'h28;           // Enter
            8'h08, 8'h7F: key_code = 8'h88;           // Clear
            " ": key_code = 8'hA0;                    // top
            "z", "Z": key_code = 8'h60;               // lower left
            "x", "X": key_code = 8'hC0;               // lower right
            default: key_code = 8'h00;
        endcase
    endfunction

    function automatic logic [3:0] dir_code(input logic [7:0] c);
        unique case (c)
            "w", "W": dir_code = 4'b1000;
            "s", "S": dir_code = 4'b0100;
            "a", "A": dir_code = 4'b0010;
            "d", "D": dir_code = 4'b0001;
            default:  dir_code = 4'b0000;
        endcase
    endfunction

    always_ff @(posedge clk) begin
        if (t_key_tm != 0) t_key_tm <= t_key_tm - 23'd1;
        else if (q_have) begin                        // the waiting key takes over
            t_key    <= q_key;
            t_key_tm <= 23'(HOLD);
            q_have   <= 1'b0;
        end else t_key <= '0;
        if (t_dir_tm != 0) t_dir_tm <= t_dir_tm - 23'd1; else t_dir <= '0;
        if (rx_valid) begin
            if (esc == 2'd2) begin                    // ESC [ x: cursor keys
                esc <= '0;
                unique case (rx_data)
                    "A": begin t_dir <= 4'b1000; t_dir_tm <= 23'(HOLD); end
                    "B": begin t_dir <= 4'b0100; t_dir_tm <= 23'(HOLD); end
                    "D": begin t_dir <= 4'b0010; t_dir_tm <= 23'(HOLD); end
                    "C": begin t_dir <= 4'b0001; t_dir_tm <= 23'(HOLD); end
                    default: ;
                endcase
            end else if (esc == 2'd1 && rx_data == "[")
                esc <= 2'd2;
            else if (rx_data == 8'h1B)
                esc <= 2'd1;
            else begin
                esc <= '0;
                if (key_code(rx_data) != 0) begin
                    if (t_key_tm != 0 && t_key != key_code(rx_data)) begin
                        q_key  <= key_code(rx_data);  // another key is held: wait for it
                        q_have <= 1'b1;
                    end else begin
                        t_key    <= key_code(rx_data);
                        t_key_tm <= 23'(HOLD);
                        q_have   <= 1'b0;
                    end
                end
                if (dir_code(rx_data) != 0) begin
                    t_dir    <= dir_code(rx_data);
                    t_dir_tm <= 23'(HOLD);
                end
            end
        end
    end

    // ------------------------------------------------------------ the controller byte
    logic [7:0] code;
    logic       u, d, l, r;

    always_comb begin
        u = (j_u || t_dir[3]) && !(j_d || t_dir[2]);
        d = (j_d || t_dir[2]) && !(j_u || t_dir[3]);
        l = (j_l || t_dir[1]) && !(j_r || t_dir[0]);
        r = (j_r || t_dir[0]) && !(j_l || t_dir[1]);
        unique case ({u, d, l, r})
            4'b1000: code = 8'h04;                    // N
            4'b1001: code = 8'h16;                    // NE
            4'b0001: code = 8'h02;                    // E
            4'b0101: code = 8'h13;                    // SE
            4'b0100: code = 8'h01;                    // S
            4'b0110: code = 8'h19;                    // SW
            4'b0010: code = 8'h08;                    // W
            4'b1010: code = 8'h1C;                    // NW
            default: code = 8'h00;
        endcase
        if (j_b1) code |= 8'hA0;
        if (j_b2) code |= 8'h60;
        if (j_en) code |= 8'h28;
        if (j_k1) code |= 8'h81;
        code |= t_key;
    end

    always_ff @(posedge clk) begin
        pad <= ~code;
        any <= code != 0;
    end
endmodule
