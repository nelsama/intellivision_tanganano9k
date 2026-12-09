// Equivalence bench: src/miasmark/intv_timing.sv with FREEZE = 0 (the Tang
// Nano 9K build: live = run, registered enables) against FREEZE = 1 (the
// original logic), both with run held high and no state writes, as on the
// board. Every output is compared on every clk_sys for several frames,
// across synchronous reset pulses at awkward points.
`default_nettype none
`timescale 1ns / 1ps

module tb_timing_freeze_eq;
    logic clk = 1'b0;
    logic reset = 1'b1;
    always #11.574 clk = ~clk;

    logic       a_ce_pix, a_live, a_ce_stic, a_ce_psg, a_ce_cpu;
    logic [8:0] a_hcnt, a_vcnt, a_vline;
    logic       b_ce_pix, b_live, b_ce_stic, b_ce_psg, b_ce_cpu;
    logic [8:0] b_hcnt, b_vcnt, b_vline;

    intv_timing #(.FREEZE(1'b1)) ref_t (
        .clk(clk), .reset(reset), .run(1'b1),
        .ce_pix(a_ce_pix), .hcnt(a_hcnt), .vcnt(a_vcnt), .vline(a_vline),
        .live(a_live), .ce_stic(a_ce_stic), .ce_psg(a_ce_psg), .ce_cpu(a_ce_cpu),
        .ss_addr(16'd0), .ss_we(1'b0), .ss_wdata(32'd0), .ss_rdata());

    intv_timing #(.FREEZE(1'b0)) dut_t (
        .clk(clk), .reset(reset), .run(1'b1),
        .ce_pix(b_ce_pix), .hcnt(b_hcnt), .vcnt(b_vcnt), .vline(b_vline),
        .live(b_live), .ce_stic(b_ce_stic), .ce_psg(b_ce_psg), .ce_cpu(b_ce_cpu),
        .ss_addr(16'd0), .ss_we(1'b0), .ss_wdata(32'd0), .ss_rdata());

    localparam int FRAME_CLK = 12 * 228 * 262;
    int unsigned n = 0, errors = 0, n_cpu = 0, n_psg = 0, n_pix = 0;

    always @(posedge clk) begin
        // compare what both drive in this clock (sampled just before the edge)
        if (!reset) begin
            n++;
            if ({a_ce_pix, a_live, a_ce_stic, a_ce_psg, a_ce_cpu, a_hcnt, a_vcnt, a_vline} !==
                {b_ce_pix, b_live, b_ce_stic, b_ce_psg, b_ce_cpu, b_hcnt, b_vcnt, b_vline}) begin
                if (errors < 10)
                    $display("FAIL clk %0d: ref pix %b live %b stic %b psg %b cpu %b h %0d v %0d | dut pix %b live %b stic %b psg %b cpu %b h %0d v %0d",
                             n, a_ce_pix, a_live, a_ce_stic, a_ce_psg, a_ce_cpu, a_hcnt, a_vcnt,
                             b_ce_pix, b_live, b_ce_stic, b_ce_psg, b_ce_cpu, b_hcnt, b_vcnt);
                errors++;
            end
            n_cpu += a_ce_cpu; n_psg += a_ce_psg; n_pix += a_ce_pix;
        end
    end

    initial begin
        repeat (3) @(posedge clk);
        reset <= 1'b0;
        repeat (FRAME_CLK + 1234) @(posedge clk);
        reset <= 1'b1;                       // reset in mid-frame, mid-pixel
        @(posedge clk);
        reset <= 1'b0;
        repeat (2 * FRAME_CLK + 7) @(posedge clk);
        reset <= 1'b1;                       // a longer reset
        repeat (5) @(posedge clk);
        reset <= 1'b0;
        repeat (FRAME_CLK) @(posedge clk);
        $display("%0d clocks compared, %0d ce_pix, %0d ce_psg, %0d ce_cpu, %0d mismatches",
                 n, n_pix, n_psg, n_cpu, errors);
        if (errors == 0 && n_cpu > 0) $display("TB_FREEZE_EQ pass");
        else $display("TB_FREEZE_EQ FAIL");
        $finish;
    end
endmodule
