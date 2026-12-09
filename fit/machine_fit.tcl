# Gowin fit probe for Miasmark's intv_machine (base console, extras tied off)
# on the Tang Nano 9K (GW1NR-9C). Run from the repo root: gw_sh fit/machine_fit.tcl
set ref "../ref/openFPGA-Intellivision/src/fpga/core"

set_device GW1NR-LV9QN88PC6/I5 -device_version C
foreach f {intv_ss_pkg intv_jlp_pkg cp1610 intv_bus intv_stic intv_psg intv_ram
           intv_ecs intv_tape intv_tape_store intv_voice sp0256 intv_jlp
           intv_jlp_store intv_machine} {
    add_file -type verilog "$ref/$f.sv"
}
add_file -type verilog "fit/machine_fit_top.sv"
set_option -top_module machine_fit_top
set_option -verilog_std sysv2017
set_option -looplimit 10000
set_option -output_base_name machine_fit
run syn
