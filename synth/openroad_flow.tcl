# OpenROAD Place-and-Route Flow Script for SKY130 (no ORFS required)

set DESIGN_NAME "systolic_accelerator_top"
set_thread_count 4

proc resolve_sky130_pdk {} {
    if {[info exists ::env(PDK_ROOT)] && $::env(PDK_ROOT) ne ""} {
        set cand "$::env(PDK_ROOT)/sky130A"
        if {[file isdirectory $cand]} { return $cand }
        if {[file isdirectory $::env(PDK_ROOT)]} { return $::env(PDK_ROOT) }
    }
    set volare_dirs [glob -nocomplain "$::env(HOME)/.volare/volare/sky130/versions/*/sky130A"]
    if {[llength $volare_dirs] > 0} {
        return [lindex [lsort $volare_dirs] end]
    }
    set ciel_dirs [glob -nocomplain "$::env(HOME)/.ciel/ciel/sky130/versions/*/sky130A"]
    if {[llength $ciel_dirs] > 0} {
        return [lindex [lsort $ciel_dirs] end]
    }
    if {[file isdirectory "/usr/share/pdk/sky130A"]} {
        return "/usr/share/pdk/sky130A"
    }
    return ""
}

puts "=== STAGE 0: Read PDK, Netlist & SDC ==="
set pdk_dir [resolve_sky130_pdk]
set tech_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef"
set cell_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef"
set lib_file "$pdk_dir/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
set rcx_rules "$pdk_dir/libs.tech/openlane/rules.openrcx.sky130A.nom.magic"

if {$pdk_dir eq "" || ![file exists $tech_lef] || ![file exists $cell_lef] || ![file exists $lib_file]} {
    puts stderr "ERROR: SKY130 PDK LEF/LIB files not found. Set PDK_ROOT or install sky130A via volare."
    exit 1
}
if {![file exists "synth_netlist.v"]} {
    puts stderr "ERROR: synth_netlist.v not found. Run synthesis first."
    exit 1
}

file mkdir reports openroad

read_lef $tech_lef
read_lef $cell_lef
read_liberty $lib_file
read_verilog synth_netlist.v
link_design $DESIGN_NAME
# Fail early if any top-level port was severed during netlist import.
set _block [ord::get_db_block]
set _disc 0
set _ports 0
foreach _bt [$_block getBTerms] {
    incr _ports
    set _net [$_bt getNet]
    if {$_net eq "NULL" || [llength [$_net getITerms]] == 0} {
        puts stderr "ERROR: Disconnected top-level port: [$_bt getName]"
        incr _disc
    }
}
puts "Top-level port check: $_ports ports, $_disc disconnected."
if {$_disc > 0} {
    exit 1
}
read_sdc synth/constraints.sdc

set drc_excl_file "$pdk_dir/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells"
if {[file exists $drc_excl_file]} {
    set fh [open $drc_excl_file r]
    set excl_list {}
    while {[gets $fh line] >= 0} {
        set line [string trim $line]
        if {$line ne "" && ![string match "#*" $line]} {
            lappend excl_list "sky130_fd_sc_hd__*/$line"
            lappend excl_list $line
        }
    }
    close $fh
    set_dont_use [get_lib_cells -quiet $excl_list]
    puts "Marked DRC-excluded SKY130 cells dont_use."
}
# Also mark probe cells dont_use unconditionally
set_dont_use [get_lib_cells -quiet *probe*]
puts "STAGE 0 PASS: Design linked and constrained."

puts "=== STAGE 1: Floorplan & Tracks ==="
initialize_floorplan -utilization 45 -aspect_ratio 1.0 -core_space 10 -site unithd
make_tracks li1  -x_offset 0.23 -x_pitch 0.46 -y_offset 0.17 -y_pitch 0.34
make_tracks met1 -x_offset 0.17 -x_pitch 0.34 -y_offset 0.17 -y_pitch 0.34
make_tracks met2 -x_offset 0.23 -x_pitch 0.46 -y_offset 0.23 -y_pitch 0.46
make_tracks met3 -x_offset 0.34 -x_pitch 0.68 -y_offset 0.34 -y_pitch 0.68
make_tracks met4 -x_offset 0.46 -x_pitch 0.92 -y_offset 0.46 -y_pitch 0.92
make_tracks met5 -x_offset 1.70 -x_pitch 3.40 -y_offset 1.70 -y_pitch 3.40
report_design_area
puts "STAGE 1 PASS: Floorplan initialized."

puts "=== STAGE 2: Pin Placement ==="
place_pins -hor_layers met3 -ver_layers met2
puts "STAGE 2 PASS: Pins placed."

puts "=== STAGE 3: Tap Cells & Endcaps ==="
tapcell -tapcell_master sky130_fd_sc_hd__tapvpwrvgnd_1 \
        -endcap_master sky130_fd_sc_hd__decap_3 \
        -distance 13
puts "STAGE 3 PASS: Tap cells inserted."

puts "=== STAGE 4: Power Delivery Network (PDN) ==="
add_global_connection -net VDD -inst_pattern .* -pin_pattern {^VPWR$} -power
add_global_connection -net VDD -inst_pattern .* -pin_pattern {^VPB$} -power
add_global_connection -net VSS -inst_pattern .* -pin_pattern {^VGND$} -ground
add_global_connection -net VSS -inst_pattern .* -pin_pattern {^VNB$} -ground
global_connect
set_voltage_domain -name CORE -power VDD -ground VSS
define_pdn_grid -name stdcell_grid -voltage_domains CORE
add_pdn_stripe -grid stdcell_grid -layer met1 -width 0.48 -followpins
add_pdn_stripe -grid stdcell_grid -layer met4 -width 1.60 -pitch 50.0 -offset 13.0
add_pdn_stripe -grid stdcell_grid -layer met5 -width 1.60 -pitch 50.0 -offset 13.0
add_pdn_connect -grid stdcell_grid -layers {met1 met4}
add_pdn_connect -grid stdcell_grid -layers {met4 met5}
pdngen
puts "STAGE 4 PASS: PDN generated."

puts "=== STAGE 5: Tie Cells, Design Repair & Global/Detailed Placement ==="
insert_tiecells sky130_fd_sc_hd__conb_1/HI -prefix "TIE_HI_"
insert_tiecells sky130_fd_sc_hd__conb_1/LO -prefix "TIE_LO_"
set_wire_rc -signal -layer met2
set_wire_rc -clock -layer met3
estimate_parasitics -placement
repair_design
global_placement -density 0.60 -routability_driven -timing_driven
detailed_placement
check_placement -verbose
estimate_parasitics -placement
puts "Post-Placement Area/Timing:"
report_design_area
report_wns
report_worst_slack -min
puts "STAGE 5 PASS: Placement complete."

puts "=== STAGE 6: Clock Tree Synthesis (CTS) & Post-CTS Repair ==="
repair_clock_inverters
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_4 \
                     -buf_list {sky130_fd_sc_hd__clkbuf_1 sky130_fd_sc_hd__clkbuf_2 sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8} \
                     -sink_clustering_enable
set_propagated_clock [all_clocks]
repair_clock_nets
detailed_placement
estimate_parasitics -placement
repair_timing -setup -hold -hold_margin 0.10
detailed_placement
estimate_parasitics -placement
puts "Post-CTS Area/Timing:"
report_design_area
report_wns
report_worst_slack -min
puts "STAGE 6 PASS: CTS and timing repair complete."

puts "=== STAGE 7: Global & Detailed Routing ==="
set_routing_layers -signal met1-met5 -clock met3-met5
global_route -congestion_iterations 50 -verbose
estimate_parasitics -global_routing
puts "Post-Global-Route Timing:"
report_wns
report_worst_slack -min

detailed_route -bottom_routing_layer met1 -top_routing_layer met5 -droute_end_iter 15 -clean_patches -output_drc reports/openroad_drc.rpt -verbose 1
puts "STAGE 7 PASS: Detailed routing complete."

puts "=== STAGE 8: Parasitic Extraction & Final Post-Route STA ==="
puts "--- Parasitic annotation BEFORE extract_parasitics ---"
report_parasitic_annotation
if {[file exists $rcx_rules]} {
    define_process_corner -ext_model_index 0 X
    extract_parasitics -ext_model_file $rcx_rules
} else {
    extract_parasitics -lef_res
}
write_spef openroad/route.spef
puts "--- Parasitic annotation AFTER extract_parasitics ---"
report_parasitic_annotation

report_design_area
report_wns
report_tns
report_worst_slack -max
report_worst_slack -min
report_checks -path_delay max -format full_clock_expanded -digits 3 > reports/openroad_setup.rpt
report_checks -path_delay min -format full_clock_expanded -digits 3 > reports/openroad_hold.rpt
report_power > reports/openroad_power.rpt
report_wns > reports/openroad_wns.rpt
report_worst_slack -min > reports/openroad_whs.rpt
write_db openroad/route_pre_fill.odb

puts "=== STAGE 8b: Filler Placement & Final Exports ==="
filler_placement {sky130_fd_sc_hd__fill_8 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_1} -prefix FILLER_
global_connect
puts "Post-Filler Area:"
report_design_area

write_def openroad/route.def
write_verilog openroad/route.v
write_verilog -include_pwr_gnd openroad/route_pwr.v
write_db openroad/route.odb

puts "STAGE 8 PASS: OpenROAD P&R, filler placement, and exports complete."
exit 0
