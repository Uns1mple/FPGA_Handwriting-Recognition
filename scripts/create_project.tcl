set root [file normalize [file join [file dirname [info script]] ..]]
# The project is disposable. Read the complete inventory on every build.
create_project -force camera_lenet_lcd [file join $root build project] -part xc7z020clg400-2
set_property target_language Verilog [current_project]
set cache [file join $root build ip_cache]
if {[info exists ::env(VIVADO_IP_CACHE)]} {set cache $::env(VIVADO_IP_CACHE)}
file mkdir $cache
set_property ip_output_repo $cache [current_project]
set_property ip_cache_permissions {read write} [current_project]
set fd [open [file join $root sources.list]]
set manifest [split [string trim [read $fd]] "\n"]
close $fd
set roms {}
set incdirs {}
foreach line $manifest {
    lassign $line kind rel
    set src [file join $root $rel]
    if {![file isfile $src]} {error "Missing $kind source: $rel"}
    switch -- $kind {
        rtl {add_files -norecurse $src}
        rom {lappend roms $src; add_files -norecurse $src}
        header {lappend incdirs [file dirname $src]}
        constraint {add_files -fileset constrs_1 -norecurse $src}
        test {}
        default {error "Unknown source role: $kind"}
    }
}
set_property include_dirs [lsort -unique $incdirs] [current_fileset]
set_property top lcd_top [current_fileset]
create_ip -name ila -vendor xilinx.com -library ip -version 6.2 -module_name ila_uart
set widths {1 32 32 16 1 1 1 1 8 1 1 32 32 32 32 32 1 32 32 32 6 1 1 32 1 1 32 32 32 16 4 32 16 32 32 32 32 16 17 1 32 1 16 16 1 1 12}
if {[llength $widths]!=47} {error "ILA probe map length mismatch"}
set cfg [list CONFIG.C_NUM_OF_PROBES {47} CONFIG.C_DATA_DEPTH {1024}]
set i 0
foreach width $widths {lappend cfg CONFIG.C_PROBE${i}_WIDTH $width; incr i}
set_property -dict $cfg [get_ips ila_uart]
set_property GENERATE_SYNTH_CHECKPOINT false [get_files -all *ila_uart.xci]
generate_target all [get_ips ila_uart]
update_compile_order -fileset sources_1
