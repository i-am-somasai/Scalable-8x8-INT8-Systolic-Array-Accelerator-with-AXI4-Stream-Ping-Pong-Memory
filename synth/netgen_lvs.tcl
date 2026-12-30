# Netgen LVS Tcl script: extracted SPICE vs powered routed Verilog + SKY130 cell SPICE
# Invoked by synth/gds_lvs.sh with env vars:
#   PDK_DIR, DESIGN_NAME, SPICE_IN, VERILOG_IN, LVS_RPT, MAGIC_EXT_USE_GDS=1

set pdk_dir     $::env(PDK_DIR)
set design_name $::env(DESIGN_NAME)
set spice_in    $::env(SPICE_IN)
set verilog_in  $::env(VERILOG_IN)
set lvs_rpt     $::env(LVS_RPT)

set setup_tcl   "$pdk_dir/libs.tech/netgen/sky130A_setup.tcl"
set cell_spice  "$pdk_dir/libs.ref/sky130_fd_sc_hd/spice/sky130_fd_sc_hd.spice"

set circuit1 [readnet spice $spice_in]
set circuit2 [readnet spice $cell_spice]
readnet verilog $verilog_in $circuit2

lvs "$circuit1 $design_name" "$circuit2 $design_name" $setup_tcl $lvs_rpt
quit
