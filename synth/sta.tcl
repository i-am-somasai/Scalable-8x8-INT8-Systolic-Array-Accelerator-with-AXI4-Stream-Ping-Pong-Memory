# OpenSTA timing script for SKY130 PDK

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

set pdk_dir [resolve_sky130_pdk]
set lib_file "$pdk_dir/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

if {$pdk_dir ne "" && [file exists $lib_file]} {
    read_liberty $lib_file
} else {
    puts stderr "ERROR: SKY130 liberty file not found. Set PDK_ROOT or install sky130A via volare."
    exit 1
}

if {[file exists "synth_netlist.v"]} {
    read_verilog synth_netlist.v
} else {
    puts stderr "ERROR: synth_netlist.v not found. Run synthesis first."
    exit 1
}

file mkdir reports
link_design systolic_accelerator_top
read_sdc synth/constraints.sdc

report_checks -path_delay max -format full -digits 3 > reports/sta_setup.rpt
report_checks -path_delay min -format full -digits 3 > reports/sta_hold.rpt
report_power > reports/sta_power.rpt
report_wns > reports/sta_wns.rpt
report_tns > reports/sta_tns.rpt

puts "OpenSTA analysis complete."
exit 0
