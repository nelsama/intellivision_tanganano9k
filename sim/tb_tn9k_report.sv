// Bench for intv_tn9k_report: decodes the UART and checks the lines.
`default_nettype none
`timescale 1ns / 1ps

module tb_tn9k_report;
    logic clk = 1'b0;
    always #5 clk = ~clk;
    logic tx;
    localparam int BIT = 8;

    intv_tn9k_report #(
        .LEN(18), .TPL("ST=## M=# F=#### X"), .NNIB(7),
        .CLKS_PER_BIT(BIT), .PERIOD_BITS(14)
    ) dut (.clk(clk), .snap(28'hA53BEEF), .tx(tx));

    string line = "";
    int lines = 0, errors = 0;
    initial begin
        forever begin
            logic [7:0] b;
            @(negedge tx);
            repeat (BIT + BIT / 2) @(posedge clk);
            for (int i = 0; i < 8; i++) begin
                b[i] = tx;
                repeat (BIT) @(posedge clk);
            end
            if (b == 8'h0A) begin
                $display("  line: %s", line);
                if (line != "ST=A5 M=3 F=BEEF X\r") begin
                    $display("FAIL: want 'ST=A5 M=3 F=BEEF X'"); errors++;
                end
                lines++; line = "";
            end else
                line = {line, string'(b)};
        end
    end

    initial begin
        repeat (40_000) @(posedge clk);
        if (lines >= 2 && errors == 0) $display("TB_REPORT pass");
        else $display("TB_REPORT FAIL (%0d lines, %0d errors)", lines, errors);
        $finish;
    end
endmodule
