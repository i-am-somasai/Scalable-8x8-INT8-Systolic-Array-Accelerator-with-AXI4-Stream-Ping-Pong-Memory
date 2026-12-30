# Yosys synthesis script for SKY130 PDK
yosys -import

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
set lib_file ""
if {$pdk_dir ne ""} {
    set lib_file "$pdk_dir/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
}
set has_sky130 [expr {$lib_file ne "" && [file exists $lib_file]}]
if {!$has_sky130} {
    puts "NOTE: SKY130 liberty file not found (set PDK_ROOT or install sky130A via volare); running generic Yosys synthesis."
}

# Read all RTL files
read_verilog -sv rtl/pe/systolic_pe.sv
read_verilog -sv rtl/array/systolic_array.sv
read_verilog -sv rtl/memory/ping_pong_buffer.sv
read_verilog -sv rtl/memory/buffer_controller.sv
read_verilog -sv rtl/control/array_feeder.sv
read_verilog -sv rtl/control/accelerator_controller.sv
read_verilog -sv rtl/axi/axi_stream_input.sv
read_verilog -sv rtl/axi/output_requant.sv
read_verilog -sv rtl/axi/axi_stream_output.sv
read_verilog -sv rtl/top/systolic_accelerator_top.sv

# Elaborate top module
hierarchy -check -top systolic_accelerator_top

# High-level synthesis
synth -top systolic_accelerator_top

if {$has_sky130} {
    # Map to sky130 cells
    read_liberty -lib $lib_file
    dfflibmap -liberty $lib_file
    abc -liberty $lib_file
}

# Clean up
opt_clean -purge

if {$has_sky130} {
    stat -liberty $lib_file
} else {
    stat
}

# Flatten before writing the structural netlist so OpenROAD does not sever
# submodule feedthrough assigns (e.g. axi_stream_input wr_data_a/b = s_axis_tdata).
flatten

# Write output netlist and strip structural 'signed' keywords for OpenSTA/OpenROAD compatibility
write_verilog -noattr synth_netlist.v
set fh [open "synth_netlist.v" r]
set net_txt [read $fh]
close $fh
regsub -all {\m(wire|input|output) signed } $net_txt {\1 } net_txt
set fh [open "synth_netlist.v" w]
puts -nonewline $fh $net_txt
close $fh

puts "Synthesis completed."
