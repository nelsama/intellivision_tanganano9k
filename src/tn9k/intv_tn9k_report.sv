// Periodic text report on the UART (115200 8N1 on the board's USB), for
// debugging on the board. Same idea as uart_report.vhd of ../c64-Tangnano9k
// and ../NEC-PCENGINE_tangnano9k, written in SystemVerilog so that the
// template is an ordinary parameter.
//
// Every 2^PERIOD_BITS clocks (and at start) snap is captured and TPL sent;
// each '#' in TPL becomes the next nibble of snap in hex, most significant
// first. TPL has exactly NNIB '#'; LEN is its length in characters. Pass it
// as a string literal; CR LF is added after it.

`default_nettype none

module intv_tn9k_report #(
    parameter int                 LEN          = 1,
    parameter logic [8*LEN-1:0]   TPL          = '0,
    parameter int                 NNIB         = 1,
    parameter int                 CLKS_PER_BIT = 375,    // 43.2 MHz / 115200
    parameter int                 PERIOD_BITS  = 24      // ~0.39 s at 43.2 MHz
) (
    input  wire logic                clk,
    input  wire logic [4*NNIB-1:0]   snap,
    output logic                     tx
);
    logic [PERIOD_BITS-1:0] cnt = '0;
    logic                   active = 1'b0, start = 1'b0, hold = 1'b0;
    logic [8:0]             pos = 9'd0;
    logic [4*NNIB-1:0]      sh = '0;
    logic [7:0]             data = '0;
    logic [9:0]             sr = '1;
    logic [3:0]             nb = '0;
    logic [15:0]            bc = '0;

    assign tx = sr[0];

    function automatic logic [7:0] hex(input logic [3:0] n);
        hex = n < 4'd10 ? 8'h30 + {4'd0, n} : 8'h37 + {4'd0, n};
    endfunction

    // the line ends with CR LF after the template
    wire [7:0] ch = int'(pos) == LEN     ? 8'h0D :
                    int'(pos) == LEN + 1 ? 8'h0A :
                    TPL[8*(LEN-1-int'(pos)) +: 8];

    always_ff @(posedge clk) begin
        cnt   <= cnt + 1'b1;
        start <= 1'b0;
        hold  <= 1'b0;

        // transmitter
        if (nb == 0) begin
            if (start) begin
                sr <= {1'b1, data, 1'b0};
                nb <= 4'd10;
                bc <= 16'(CLKS_PER_BIT - 1);
            end
        end else if (bc == 0) begin
            sr <= {1'b1, sr[9:1]};
            nb <= nb - 4'd1;
            bc <= 16'(CLKS_PER_BIT - 1);
        end else
            bc <= bc - 16'd1;

        // sequencer
        if (!active) begin
            if (cnt == 0) begin
                active <= 1'b1;
                pos    <= '0;
                sh     <= snap;
            end
        end else if (!start && !hold && nb == 0) begin
            if (ch == "#") begin
                data <= hex(sh[4*NNIB-1 -: 4]);
                sh   <= sh << 4;
            end else
                data <= ch;
            start <= 1'b1;
            hold  <= 1'b1;
            if (int'(pos) == LEN + 1) active <= 1'b0;
            else                      pos <= pos + 9'd1;
        end
    end
endmodule
