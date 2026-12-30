# Magic script: DEF/LEF -> GDS stream-out, full Magic DRC, and LVS SPICE extraction
# Invoked by synth/gds_lvs.sh with env vars:
#   PDK_DIR, DESIGN_NAME, DEF_FILE, GDS_OUT, SPICE_OUT, DRC_RPT, EXT_DIR
# Optional env vars:
#   SKIP_DRC=1, SKIP_EXT=1

set pdk_dir     $::env(PDK_DIR)
set design_name $::env(DESIGN_NAME)
set def_file    $::env(DEF_FILE)
set gds_out     $::env(GDS_OUT)
set spice_out   $::env(SPICE_OUT)
set drc_rpt     $::env(DRC_RPT)
set ext_dir     $::env(EXT_DIR)

set tech_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef"
set cell_lef "$pdk_dir/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef"
set cell_gds "$pdk_dir/libs.ref/sky130_fd_sc_hd/gds/sky130_fd_sc_hd.gds"

set skip_drc [expr {[info exists ::env(SKIP_DRC)] && $::env(SKIP_DRC) eq "1"}]
set skip_ext [expr {[info exists ::env(SKIP_EXT)] && $::env(SKIP_EXT) eq "1"}]

drc off

puts "\[INFO\] Reading LEFs and DEF for $design_name..."
flush stdout
lef read $tech_lef
lef read $cell_lef
def read $def_file

puts "\[INFO\] Reading standard-cell GDS ($cell_gds) for full geometry..."
flush stdout
gds readonly true
gds rescale false
gds read $cell_gds

load $design_name -dereference
select top cell

puts "\[INFO\] Writing GDS to $gds_out..."
flush stdout
cif *hier write disable
gds write $gds_out
puts "\[INFO\] GDS stream-out complete."
flush stdout

if {!$skip_drc} {
    puts "\[INFO\] Running full Magic DRC (drc(full), euclidean on)..."
    flush stdout
    load $design_name
    select top cell
    drc euclidean on
    drc style drc(full)
    drc check
    drc catchup
    set drcresult [drc listall why]
    set oscale [cif scale out]

    set fout [open $drc_rpt w]
    set count 0
    puts $fout "$design_name"
    puts $fout "----------------------------------------"
    foreach {errtype coordlist} $drcresult {
        puts $fout $errtype
        puts $fout "----------------------------------------"
        foreach coord $coordlist {
            set bllx [expr {$oscale * [lindex $coord 0]}]
            set blly [expr {$oscale * [lindex $coord 1]}]
            set burx [expr {$oscale * [lindex $coord 2]}]
            set bury [expr {$oscale * [lindex $coord 3]}]
            puts $fout [format " %.3fum %.3fum %.3fum %.3fum" $bllx $blly $burx $bury]
            incr count
        }
        puts $fout "----------------------------------------"
    }
    puts $fout "\[INFO\] COUNT: $count"
    close $fout
    puts "\[INFO\] Magic DRC complete: COUNT=$count -> $drc_rpt"
    flush stdout
}

if {!$skip_ext} {
    puts "\[INFO\] Extracting LVS SPICE netlist to $spice_out..."
    flush stdout
    set orig_pwd [pwd]
    file mkdir $ext_dir
    cd $ext_dir
    load $design_name -dereference
    extract do local
    extract no capacitance
    extract no coupling
    extract no resistance
    extract no adjust
    extract unique
    extract all
    ext2spice lvs
    ext2spice -o [file join $orig_pwd $spice_out]
    cd $orig_pwd
    puts "\[INFO\] LVS SPICE extraction complete."
    flush stdout
}

exit 0
