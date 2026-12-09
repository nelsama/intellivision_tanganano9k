# Full Gowin flow (synthesis + place and route) for intv_tn9k_top on the
# Tang Nano 9K. Run from the repo root: gw_sh fit/tn9k_pnr.tcl
# Reference sources live outside the repo (see docs/plan.md).
set ref  "../ref/openFPGA-Intellivision/src/fpga/core"
set mia  "src/miasmark"
set b65  "../fpga-6502-16k/src"

set_device GW1NR-LV9QN88PC6/I5 -device_version C

foreach f {intv_ss_pkg intv_jlp_pkg cp1610
           intv_ecs intv_tape intv_tape_store intv_voice sp0256 intv_jlp
           intv_jlp_store intv_machine intv_palette} {
    add_file -type verilog "$ref/$f.sv"
}
add_file -type verilog "$mia/intv_ram.sv"
add_file -type verilog "$mia/intv_timing.sv"
foreach f {intv_bus intv_stic intv_psg} { add_file -type verilog "$mia/$f.sv" }
foreach f {psram/psram_burst hdmi/tmds_encoder_2 hdmi/hdmi_tx hdmi/clk_27x5 hdmi/hdmi_phy} {
    add_file -type vhdl "$b65/$f.vhd"
}
foreach f {tn9k_pll_sys intv_psram_xing intv_tn9k_rom intv_tn9k_mem intv_tn9k_pad intv_tn9k_sd intv_tn9k_console intv_video_hdmi intv_tn9k_top} {
    add_file -type verilog "src/tn9k/$f.sv"
}
add_file -type cst "src/tn9k/intv_tn9k.cst"
add_file -type sdc "src/tn9k/intv_tn9k.sdc"

set_option -top_module intv_tn9k_top
set_option -verilog_std sysv2017
set_option -vhdl_std vhd2008
set_option -looplimit 10000
set_option -output_base_name intv_tn9k
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -place_option 1
run all
