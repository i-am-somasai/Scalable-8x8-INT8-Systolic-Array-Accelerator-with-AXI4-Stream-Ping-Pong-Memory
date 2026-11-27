# OpenROAD Place-and-Route Flow Script for SKY130

set DESIGN_NAME "systolic_accelerator_top"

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

puts "Starting OpenROAD physical design flow for $DESIGN_NAME"

set pdk_dir [resolve_sky130_pdk]
set tech_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef"
set cell_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef"
set lib_file "$pdk_dir/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

if {$pdk_dir ne "" && [file exists $tech_lef] && [file exists $cell_lef] && [file exists $lib_file]} {
    read_lef $tech_lef
    read_lef $cell_lef
    read_liberty $lib_file
} else {
    puts stderr "ERROR: SKY130 PDK LEF/LIB files not found. Set PDK_ROOT or install sky130A via volare."
    exit 1
}

if {![file exists "synth_netlist.v"]} {
    puts stderr "ERROR: synth_netlist.v not found. Run synthesis first."
    exit 1
}

file mkdir reports openroad

read_verilog synth_netlist.v
link_design $DESIGN_NAME
read_sdc synth/constraints.sdc

# Floorplan
initialize_floorplan -utilization 60 -aspect_ratio 1.0 -core_space 10
place_pins -random -hor_layers met3 -ver_layers met2

# Power Grid
add_global_connection -net VDD -inst_pattern .* -pin_pattern VPWR -power
add_global_connection -net VDD -inst_pattern .* -pin_pattern VPB -power
add_global_connection -net VSS -inst_pattern .* -pin_pattern VGND -ground
add_global_connection -net VSS -inst_pattern .* -pin_pattern VNB -ground

# Placement & CTS
global_placement -density 0.6
repair_clock_inverters
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_1 -buf_list sky130_fd_sc_hd__clkbuf_2 -wire_rc_layer met3
detailed_placement

# Routing
set_routing_layers -signal met1-met5 -clock met3-met5
global_route
detailed_route

# Extraction & Reports
extract_parasitics -global_routing
report_checks -path_delay max -format full -digits 3 > reports/openroad_setup.rpt
report_checks -path_delay min -format full -digits 3 > reports/openroad_hold.rpt
report_power > reports/openroad_power.rpt

write_def openroad/route.def
write_verilog openroad/route.v

puts "OpenROAD flow complete."
exit 0
