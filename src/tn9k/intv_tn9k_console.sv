// Keyboard monitor on the UART (115200 8N1 on the board's USB): a help text when the
// board starts (and again when "?" is typed) and an echo of what is typed. The keys
// themselves are read by intv_tn9k_pad, which reads the same line.
//
// In TPL a '|' is a new line (CR LF). Echo: printable characters as they are, Enter
// as CR LF, Backspace / Del erases the last character on the screen, LF and the
// cursor keys' ESC sequences are not echoed.

`default_nettype none

module intv_tn9k_console #(
    parameter int                 LEN          = 1,
    parameter logic [8*LEN-1:0]   TPL          = '0,
    parameter int                 CLKS_PER_BIT = 375     // 43.2 MHz / 115200
) (
    input  wire logic       clk,
    input  wire logic       rx_valid,
    input  wire logic [7:0] rx_data,
    input  wire logic       note,            // a pulse: say which hand controller is on
    input  wire logic [1:0] mode,            // 0 both, 1 left, 2 right
    output logic            tx
);
    // transmitter
    logic [9:0]  sr = '1;
    logic [3:0]  nb = '0;
    logic [15:0] bc = '0;
    assign tx = sr[0];

    // what was typed, waiting to be echoed
    logic [7:0]  fifo [16];
    logic [3:0]  wp = '0, rp = '0;
    logic [1:0]  esc = '0;                   // 1: ESC seen, 2: ESC [ seen

    logic        ban = 1'b1;                 // the help text is being sent
    logic        again = 1'b0;               // "?" typed: send it again
    logic [8:0]  pos = '0;
    logic [1:0]  pend = '0;                  // 1 LF, 2 space, 3 backspace: to follow

    // the controller note: "[mando: ...]"
    localparam logic [8*18-1:0] M0 = "|[mando: AMBOS]|> ";
    localparam logic [8*22-1:0] M1 = "|[mando: IZQUIERDO]|> ";
    localparam logic [8*20-1:0] M2 = "|[mando: DERECHO]|> ";
    logic        msg = 1'b0;
    logic [1:0]  mmode = '0;
    logic [5:0]  mpos = '0;
    wire  [5:0]  mlen = mmode == 2'd1 ? 6'd22 : mmode == 2'd2 ? 6'd20 : 6'd18;
    wire  [7:0]  mch  = mmode == 2'd1 ? M1[8*(21-int'(mpos)) +: 8] :
                        mmode == 2'd2 ? M2[8*(19-int'(mpos)) +: 8] :
                                        M0[8*(17-int'(mpos)) +: 8];

    logic [7:0]  sb;
    logic        go;
    logic [7:0]  c;

    always_ff @(posedge clk) begin
        go = 1'b0;
        sb = 8'h00;
        c  = 8'h00;

        // typed characters
        if (rx_valid) begin
            if (esc == 2'd2)
                esc <= 2'd0;
            else if (esc == 2'd1 && rx_data == "[")
                esc <= 2'd2;
            else begin
                esc <= 2'd0;
                if (rx_data == 8'h1B)
                    esc <= 2'd1;
                else if (rx_data != 8'h0A) begin
                    if (wp + 4'd1 != rp) begin
                        fifo[wp] <= rx_data;
                        wp       <= wp + 4'd1;
                    end
                    if (rx_data == "?") again <= 1'b1;
                end
            end
        end

        // transmitter
        if (nb == 0) begin
            if (pend != 0) begin
                sb = pend == 2'd1 ? 8'h0A : pend == 2'd2 ? 8'h20 : 8'h08;
                go = 1'b1;
                pend <= pend == 2'd2 ? 2'd3 : 2'd0;
            end else if (wp != rp) begin
                c  = fifo[rp];
                rp <= rp + 4'd1;
                if (c == 8'h0D) begin
                    sb = 8'h0D; go = 1'b1; pend <= 2'd1;
                end else if (c == 8'h7F || c == 8'h08) begin
                    sb = 8'h08; go = 1'b1; pend <= 2'd2;
                end else if (c >= 8'h20 && c <= 8'h7E) begin
                    sb = c; go = 1'b1;
                end
            end else if (msg) begin
                c = mch;
                if (c == "|") begin
                    sb = 8'h0D; go = 1'b1; pend <= 2'd1;
                end else begin
                    sb = c; go = 1'b1;
                end
                if (mpos == mlen - 6'd1) msg <= 1'b0;
                else                     mpos <= mpos + 6'd1;
            end else if (ban) begin
                c = TPL[8*(LEN-1-int'(pos)) +: 8];
                if (c == "|") begin
                    sb = 8'h0D; go = 1'b1; pend <= 2'd1;
                end else begin
                    sb = c; go = 1'b1;
                end
                if (int'(pos) == LEN - 1) ban <= 1'b0;
                else                      pos <= pos + 9'd1;
            end
            if (go) begin
                sr <= {1'b1, sb, 1'b0};
                nb <= 4'd10;
                bc <= 16'(CLKS_PER_BIT - 1);
            end
        end else if (bc == 0) begin
            sr <= {1'b1, sr[9:1]};
            nb <= nb - 4'd1;
            bc <= 16'(CLKS_PER_BIT - 1);
        end else
            bc <= bc - 16'd1;

        if (note) begin
            msg   <= 1'b1;
            mpos  <= '0;
            mmode <= mode;
        end
        if (again) begin
            again <= 1'b0;
            ban   <= 1'b1;
            pos   <= '0;
        end
    end
endmodule
