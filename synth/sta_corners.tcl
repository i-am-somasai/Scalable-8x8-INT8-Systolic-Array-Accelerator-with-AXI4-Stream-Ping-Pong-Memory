# Multi-corner STA script for SKY130 using OpenROAD's routed database
# (nominal global-route RC estimation — no buggy SPEF name-map round-trip).
# Usage:
#   openroad -no_splash -exit synth/sta_corners.tcl
# Optional env vars:
#   ODB_FILE (default: openroad/route_pre_fill.odb, falls back to openroad/route.odb)

set DESIGN_NAME "systolic_accelerator_top"
set SDC "synth/constraints.sdc"
set ODB_FILE "openroad/route_pre_fill.odb"
if {[info exists ::env(ODB_FILE)] && $::env(ODB_FILE) ne ""} {
    set ODB_FILE $::env(ODB_FILE)
} elseif {![file exists $ODB_FILE] && [file exists "openroad/route.odb"]} {
    set ODB_FILE "openroad/route.odb"
}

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
if {$pdk_dir eq ""} {
    puts stderr "ERROR: SKY130 PDK not found. Set PDK_ROOT or install sky130A via volare."
    exit 1
}

set lib_dir "$pdk_dir/libs.ref/sky130_fd_sc_hd/lib"
array set corner_libs {
    tt sky130_fd_sc_hd__tt_025C_1v80.lib
    ss sky130_fd_sc_hd__ss_100C_1v60.lib
    ff sky130_fd_sc_hd__ff_n40C_1v95.lib
}
set run_corners {tt ss ff}

foreach f [list $ODB_FILE $SDC] {
    if {![file exists $f]} {
        puts stderr "ERROR: Missing required input file: $f"
        exit 1
    }
}

define_corners {*}$run_corners
foreach cname $run_corners {
    set lib_path "$lib_dir/$corner_libs($cname)"
    if {![file exists $lib_path]} {
        puts stderr "ERROR: Missing liberty file: $lib_path"
        exit 1
    }
    read_liberty -corner $cname $lib_path
}

read_db $ODB_FILE
read_sdc $SDC
set_propagated_clock [all_clocks]

# Recompute global-route parasitics on the exact routed DB so all 3 corners
# share the same RC estimator used by Stage 8 of synth/openroad_flow.tcl.
set_routing_layers -signal met1-met5 -clock met3-met5
global_route -congestion_iterations 50
estimate_parasitics -global_routing
puts "--- Parasitic annotation status ---"
report_parasitic_annotation

puts "NOTE: RC parasitics come from nominal global-route estimation (not multi-corner RC extraction)."
puts "      Database: $ODB_FILE"

foreach cname $run_corners {
    puts "\n============================================================"
    puts "CORNER: $cname ($corner_libs($cname))"
    puts "============================================================"
    puts "--- Setup (max) ---"
    report_checks -corner $cname -path_delay max -format full_clock_expanded -digits 3
    puts "--- Hold (min) ---"
    report_checks -corner $cname -path_delay min -format full_clock_expanded -digits 3
}

exit 0
