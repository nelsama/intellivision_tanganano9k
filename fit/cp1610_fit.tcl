# Gowin fit probe for Miasmark's CP1610 on the Tang Nano 9K (GW1NR-9C).
# Run from the repo root:  gw_sh fit/cp1610_fit.tcl
# The reference checkout lives outside the repo (see docs/plan.md).
set ref "../ref/openFPGA-Intellivision/src/fpga/core"

set_device GW1NR-LV9QN88PC6/I5 -device_version C
add_file -type verilog "$ref/cp1610.sv"
add_file -type verilog "fit/cp1610_fit_top.sv"
set_option -top_module cp1610_fit_top
set_option -verilog_std sysv2017
set_option -output_base_name cp1610_fit
run syn
