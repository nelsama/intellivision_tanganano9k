// Bench for intv_tn9k_console: the help text at start, the echo (Enter as CR LF, Del
// as BS space BS, ESC sequences and LF not echoed) and "?" repeating the help.
`default_nettype none
`timescale 1ns / 1ps

module tb_tn9k_console;
    logic clk = 1'b0;
    always #5 clk = ~clk;
    logic tx;
    logic rx_valid = 1'b0;
    logic [7:0] rx_data = '0;
    logic note = 1'b0;
    logic [1:0] mode = '0;
    localparam int BIT = 8;

    intv_tn9k_console #(.LEN(8), .TPL("|HELP|> "), .CLKS_PER_BIT(BIT)) dut (
        .clk(clk), .rx_valid(rx_valid), .rx_data(rx_data), .note(note), .mode(mode), .tx(tx));

    string got = "";
    initial begin
        forever begin
            logic [7:0] b;
            @(negedge tx);
            repeat (BIT + BIT / 2) @(posedge clk);
            for (int i = 0; i < 8; i++) begin
                b[i] = tx;
                repeat (BIT) @(posedge clk);
            end
            got = {got, string'(b)};
        end
    end

    task automatic key(input [7:0] k);
        @(posedge clk); rx_data <= k; rx_valid <= 1'b1;
        @(posedge clk); rx_valid <= 1'b0;
        repeat (BIT * 30) @(posedge clk);
    endtask

    string want;
    int errors = 0;
    initial begin
        repeat (BIT * 10 * 14) @(posedge clk);
        key("a"); key(8'h1B); key("["); key("A"); key(8'h0D); key(8'h0A); key(8'h7F);
        key("?");
        repeat (BIT * 10 * 14) @(posedge clk);
        @(posedge clk); mode <= 2'd1; note <= 1'b1;
        @(posedge clk); note <= 1'b0;
        repeat (BIT * 10 * 26) @(posedge clk);
        want = {8'h0D, 8'h0A, "HELP", 8'h0D, 8'h0A, "> ", "a", 8'h0D, 8'h0A, 8'h08, 8'h20, 8'h08, "?",
                8'h0D, 8'h0A, "HELP", 8'h0D, 8'h0A, "> ",
                8'h0D, 8'h0A, "[mando: IZQUIERDO]", 8'h0D, 8'h0A, "> "};
        if (got != want) begin
            $display("FAIL: got  '%s'", got);
            $display("      want '%s'", want);
            errors++;
        end
        if (errors == 0) $display("TB_CONSOLE pass");
        else             $display("TB_CONSOLE FAIL");
        $finish;
    end
endmodule
