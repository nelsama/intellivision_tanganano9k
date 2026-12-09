# Gowin fit probe for the Apache-2.0 PSRAM controller (psram_burst.vhd, from
# zf3's PsramController) reused from ../fpga-6502-16k. Run: gw_sh fit/psram_fit.tcl
set_device GW1NR-LV9QN88PC6/I5 -device_version C
add_file -type vhdl "../fpga-6502-16k/src/psram/psram_burst.vhd"
set_option -top_module psram_burst
set_option -vhdl_std vhd2008
set_option -output_base_name psram_fit
run syn
