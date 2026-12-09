// Tang Nano 9K system clocks from the 27 MHz crystal (one rPLL):
//   clk_mem    86.4 MHz  = 27 x 16 / 5   PSRAM controller (psram_burst)
//   clk_mem_p  86.4 MHz, +90 degrees     PSRAM clock pin generation
//   clk_sys    43.2 MHz  = clk_mem / 2   the Intellivision machine (clk_sys,
//                                        12 per pixel clock, 48 per CPU cycle)
// The console's own clk_sys is 42.954545 MHz (12 x NTSC colour burst);
// 27 x 35 / 22 would give it exactly, but needs a 1.23 MHz PFD, below the
// rPLL's 3 MHz minimum. 43.2 MHz runs the machine 0.57 % fast.
// VCO = 86.4 x 8 = 691.2 MHz (400..1200), PFD = 27 / 5 = 5.4 MHz.

`default_nettype none

module tn9k_pll_sys (
    input  wire logic clk27,
    output logic      clk_mem,
    output logic      clk_mem_p,
    output logic      clk_sys,
    output logic      lock
);
    rPLL #(
        .FCLKIN("27"),
        .DEVICE("GW1NR-9C"),
        .DYN_IDIV_SEL("false"),
        .IDIV_SEL(4),               // /5
        .DYN_FBDIV_SEL("false"),
        .FBDIV_SEL(15),             // x16
        .DYN_ODIV_SEL("false"),
        .ODIV_SEL(8),
        .PSDA_SEL("0100"),          // CLKOUTP: 4 x 22.5 = 90 degrees
        .DYN_DA_EN("false"),
        .DUTYDA_SEL("1000"),
        .CLKOUT_FT_DIR(1'b1),
        .CLKOUTP_FT_DIR(1'b1),
        .CLKOUT_DLY_STEP(0),
        .CLKOUTP_DLY_STEP(0),
        .CLKFB_SEL("internal"),
        .CLKOUT_BYPASS("false"),
        .CLKOUTP_BYPASS("false"),
        .CLKOUTD_BYPASS("false"),
        .DYN_SDIV_SEL(2),           // CLKOUTD = CLKOUT / 2
        .CLKOUTD_SRC("CLKOUT"),
        .CLKOUTD3_SRC("CLKOUT")
    ) pll (
        .CLKOUT(clk_mem),
        .LOCK(lock),
        .CLKOUTP(clk_mem_p),
        .CLKOUTD(clk_sys),
        .CLKOUTD3(),
        .RESET(1'b0),
        .RESET_P(1'b0),
        .CLKIN(clk27),
        .CLKFB(1'b0),
        .FBDSEL(6'd0),
        .IDSEL(6'd0),
        .ODSEL(6'd0),
        .PSDA(4'd0),
        .DUTYDA(4'd0),
        .FDLY(4'b1111)
    );
endmodule
