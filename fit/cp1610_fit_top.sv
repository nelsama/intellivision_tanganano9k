// Fit probe: Miasmark's CP1610 (MIT) on the Tang Nano 9K, save-state port
// tied off so synthesis prunes the state read-back, as the target build will.
module cp1610_fit_top (
    input  wire logic        clk,
    input  wire logic        reset,
    input  wire logic        ce,
    output logic [2:0]       phase,
    output logic [15:0]      dout,
    input  wire logic [15:0] din,
    input  wire logic        intrm,
    input  wire logic        intr,
    input  wire logic        busrq,
    output logic             busak,
    output logic             halted,
    output logic             fetch
);
    cp1610 cpu (
        .clk(clk), .reset(reset), .ce(ce),
        .cfg_hlt_imm(1'b0), .cfg_sdbd_r6_mame(1'b0),
        .phase(phase), .dout(dout), .din(din),
        .intrm(intrm), .intr(intr), .busrq(busrq), .busak(busak),
        .ebca(), .ebci(1'b0), .tci(), .pcit(),
        .halted(halted), .fetch(fetch),
        .ss_addr(16'h0000), .ss_we(1'b0), .ss_wdata(32'h0), .ss_rdata()
    );
endmodule
