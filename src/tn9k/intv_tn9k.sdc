# Clocks of intv_tn9k_top.
create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]
# rPLL: 86.4 MHz (PSRAM), the same +90 degrees, 43.2 MHz machine clk_sys
create_clock -name mem   -period 11.574 -waveform {0 5.787}     [get_nets {clk_mem}]
create_clock -name mem_p -period 11.574 -waveform {2.894 8.681} [get_nets {clk_mem_p}]
create_clock -name sys   -period 23.148 -waveform {0 11.574}    [get_nets {clk_sys}]
# HDMI pixel clock, 135 MHz / 5 inside hdmi_phy
create_clock -name pix   -period 37.037 -waveform {0 18.518}    [get_nets {clk_pix}]
# Every crossing goes through toggle synchronizers (intv_psram_xing,
# intv_video_hdmi) or a dual-clock block RAM (the frame buffer).
set_clock_groups -asynchronous -group [get_clocks {sys}] -group [get_clocks {mem mem_p}] -group [get_clocks {pix}] -group [get_clocks {clk27}]

# Multicycle paths in the machine (clk_sys). The registers below change only
# at clocks where intv_timing's sub_end is 1 (the CPU at ce_cpu, the PSG at
# its tick or a CPU write, the bus address at ce_cpu, hcnt / vcnt at
# ce_pix), and those clocks are 12 apart. Their targets here are also
# written only at such clocks, so every path between them has 12 clk_sys.
# cart_q / cart_hit change when the PSRAM answers (about 15 clk_sys after
# the request) and are read two CPU cycles (96 clk_sys) after it.
# The STIC's own per-clock sequences (row fetch, collision sweep, card
# engine) keep the one-clock check.
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/bus/cart_q* machine/bus/cart_hit* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot* machine/psg/*}] -to [get_regs {machine/cpu/*}] -setup -end 12
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/bus/cart_q* machine/bus/cart_hit* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot* machine/psg/*}] -to [get_regs {machine/cpu/*}] -hold -end 11
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/psg/* timing/hcnt*}] -to [get_regs {machine/psg/*}] -setup -end 12
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/psg/* timing/hcnt*}] -to [get_regs {machine/psg/*}] -hold -end 11
# The STIC's register file r is written only by the CPU (at ce_cpu) and at
# frame_end (a ce_cpu); rm, pix and cs / cs_row only at ce_pix; cp_arm
# takes the raster only through ce && fetch_n. coll_p and
# gm are also written by the per-clock collision sweep: they are neither
# sources nor targets here (coll_p -> r keeps the one-clock check).
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot* machine/stic/r_*}] -to [get_regs {machine/stic/r_* machine/stic/rm_* machine/stic/pix* machine/stic/cs* machine/stic/cp_arm* machine/cpu/*}] -setup -end 12
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot* machine/stic/r_*}] -to [get_regs {machine/stic/r_* machine/stic/rm_* machine/stic/pix* machine/stic/cs* machine/stic/cp_arm* machine/cpu/*}] -hold -end 11
# rm is written only at ce_pix with rf_win, when the mask unit's MOB index
# is hm (from hcnt), not the sweep's g_m: g_m does not reach rm then.
set_multicycle_path -from [get_regs {machine/stic/g_*}] -to [get_regs {machine/stic/rm_*}] -setup -end 12
set_multicycle_path -from [get_regs {machine/stic/g_*}] -to [get_regs {machine/stic/rm_*}] -hold -end 11

# coll_p bit 8 (background collision) is set only at ce_pix and cleared at
# frame_end; the sweep writes bits 0-7 and 9. The raster and rm change at
# ce_pix, r at ce_cpu.
set_multicycle_path -from [get_regs {timing/hcnt* timing/vcnt* machine/stic/r_* machine/stic/rm_*}] -to [get_regs {machine/stic/coll_p*_8_*}] -setup -end 12
set_multicycle_path -from [get_regs {timing/hcnt* timing/vcnt* machine/stic/r_* machine/stic/rm_*}] -to [get_regs {machine/stic/coll_p*_8_*}] -hold -end 11

# bus/din is a register (src/miasmark/intv_bus.sv) taken by the CPU only at
# the ce that ends a read, at least 47 clk_sys after the address and phase
# change; 10 is used, leaving room for the block RAM's clock.
set_multicycle_path -from [get_regs {machine/bus/a_* machine/cpu/* machine/stic/r_* machine/psg/* machine/bus/cart_q* machine/bus/cart_hit* machine/bus/iab_rst*}] -to [get_regs {machine/bus/din*}] -setup -end 10
set_multicycle_path -from [get_regs {machine/bus/a_* machine/cpu/* machine/stic/r_* machine/psg/* machine/bus/cart_q* machine/bus/cart_hit* machine/bus/iab_rst*}] -to [get_regs {machine/bus/din*}] -hold -end 9

# The STIC's frame latches: en_l / vdr_l are loaded only at win_end (a ce),
# hs only by a CPU write or at frame_end (both at ce).
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/stic/r_* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot*}] -to [get_regs {machine/stic/en_l* machine/stic/vdr_l* machine/stic/hs_*}] -setup -end 12
set_multicycle_path -from [get_regs {machine/cpu/* machine/bus/a_* machine/stic/r_* timing/hcnt* timing/vcnt* machine/bus/slot* machine/stic/slot*}] -to [get_regs {machine/stic/en_l* machine/stic/vdr_l* machine/stic/hs_*}] -hold -end 11

report_timing -setup -max_paths 3000 -max_common_paths 1
