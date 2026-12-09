// One-word PSRAM access from clk_sys, crossed to the memory clock.
//
// clk_sys side: a one-clock req pulse with we / waddr / wdata held until
// ack (a one-clock pulse; rdata valid with it and held after). One request
// in flight at a time. Toggle handshake: the request and answer toggles go
// through two-flop synchronizers; address and data are registered in the
// sending domain before their toggle changes, so they are stable when the
// other side acts on them.
//
// clk_mem side: drives one die of psram_burst (zf3's PsramController,
// Apache-2.0, VHDL translation from ../fpga-6502-16k) with 1-word bursts in
// fixed-latency mode (writes need it). The PSRAM is word addressed here:
// byte address = {waddr, 0}.

`default_nettype none

module intv_psram_xing #(
    parameter int FREQ = 86400000
) (
    // clk_sys side
    input  wire logic        clk_sys,
    input  wire logic        req,
    input  wire logic        we,
    input  wire logic [20:0] waddr,
    input  wire logic [15:0] wdata,
    output logic             ack,
    output logic [15:0]      rdata,

    // memory side
    input  wire logic        clk_mem,
    input  wire logic        clk_mem_p,
    input  wire logic        lock,
    output logic             psram_ck,
    output logic             psram_cs_n,
    inout  wire              psram_rwds,
    inout  wire [7:0]        psram_dq
);
    // ------------------------------------------------------------ clk_sys
    logic        req_t = 1'b0;
    logic        r_we = 1'b0;
    logic [20:0] r_addr = '0;
    logic [15:0] r_wdata = '0;
    logic [2:0]  ack_s = '0;
    logic        ack_t;                 // clk_mem
    logic [15:0] m_q;                   // clk_mem, stable when ack_t toggles

    always_ff @(posedge clk_sys) begin
        if (req) begin
            r_we    <= we;
            r_addr  <= waddr;
            r_wdata <= wdata;
            req_t   <= ~req_t;
        end
        ack_s <= {ack_s[1:0], ack_t};
        ack   <= ack_s[2] != ack_s[1];
        if (ack_s[2] != ack_s[1])
            rdata <= m_q;
    end

    // ------------------------------------------------------------ clk_mem
    logic [1:0] lk = '0;
    logic [7:0] por = '0;
    logic       rstn = 1'b0;
    logic [2:0] req_s = '0;
    logic       rd = 1'b0, wr = 1'b0;
    logic       busy, rvalid;
    logic [15:0] dout;
    logic [21:0] a = '0;
    logic [15:0] d = '0;
    typedef enum logic [1:0] {M_IDLE, M_ISSUE, M_READ, M_WRITE} mst_t;
    mst_t       mst = M_IDLE;
    logic       w_seen = 1'b0;

    initial begin ack_t = 1'b0; m_q = '0; end

    always_ff @(posedge clk_mem) begin
        // local reset: at configuration and whenever the PLL loses lock
        lk <= {lk[0], lock};
        if (!lk[1]) begin
            por  <= '0;
            rstn <= 1'b0;
        end else if (por != 8'hFF)
            por <= por + 8'd1;
        else
            rstn <= 1'b1;

        req_s <= {req_s[1:0], req_t};

        if (!rstn) begin
            mst <= M_IDLE;
            rd  <= 1'b0;
            wr  <= 1'b0;
        end else begin
            unique case (mst)
                M_IDLE:
                    if (req_s[2] != req_s[1]) begin
                        a   <= {r_addr, 1'b0};
                        d   <= r_wdata;
                        rd  <= !r_we;
                        wr  <= r_we;
                        mst <= M_ISSUE;
                    end
                M_ISSUE:
                    if (!busy) begin                 // accepted at this edge
                        rd     <= 1'b0;
                        wr     <= 1'b0;
                        w_seen <= 1'b0;
                        mst    <= wr ? M_WRITE : M_READ;
                    end
                M_READ:
                    if (rvalid) begin
                        m_q   <= dout;
                        ack_t <= ~ack_t;
                        mst   <= M_IDLE;
                    end
                M_WRITE: begin
                    w_seen <= 1'b1;                  // busy is up the clock after the accept
                    if (w_seen && !busy) begin
                        ack_t <= ~ack_t;
                        mst   <= M_IDLE;
                    end
                end
            endcase
        end
    end

    psram_burst #(.FREQ(FREQ), .LATENCY(3)) ctl (
        .clk(clk_mem), .clk_p(clk_mem_p), .resetn(rstn), .fixed(1'b1),
        .read(rd), .write(wr), .addr(a), .len(7'd1),
        .din(d), .byte_write(1'b0),
        .dout(dout), .rvalid(rvalid), .wtake(), .busy(busy),
        .psram_ck(psram_ck), .psram_cs_n(psram_cs_n),
        .psram_rwds(psram_rwds), .psram_dq(psram_dq)
    );
endmodule
