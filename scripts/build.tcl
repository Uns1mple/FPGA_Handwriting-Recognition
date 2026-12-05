set script_dir [file dirname [file normalize [info script]]]
if {[catch {
    source [file join $script_dir create_project.tcl]
    set out [file join $root output]
    file mkdir $out
    set_param general.maxThreads 4
    set romdir [file join $root build rom]
    file mkdir $romdir
    foreach rom $roms {
        file copy -force $rom $romdir
    }
    cd $romdir
    synth_design -top lcd_top -part xc7z020clg400-2
    if {![llength [get_cells -hier -quiet -filter {NAME =~ network/* && REF_NAME == DSP48E1}]]} {
        error "Expected LeNet DSP cells after synthesis"
    }
    write_checkpoint -force [file join $out post_synth.dcp]
    opt_design
    place_design
    phys_opt_design
    route_design
    write_checkpoint -force [file join $out post_route.dcp]
    report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing.rpt]
    report_utilization -hierarchical -file [file join $out utilization.rpt]
    report_drc -file [file join $out drc.rpt]
    report_timing -from [get_ports esp_spi_miso] -to [get_pins u_spi_master/miso_sample_reg/D] -delay_type max -file [file join $out spi_input_setup.rpt]
    report_timing -from [get_ports esp_spi_miso] -to [get_pins u_spi_master/miso_sample_reg/D] -delay_type min -file [file join $out spi_input_hold.rpt]
    report_exceptions -file [file join $out exceptions.rpt]
    foreach delay {max min} {
        set path [get_timing_paths -delay_type $delay -max_paths 1]
        if {[llength $path]==0 || [get_property SLACK [lindex $path 0]]<0} {
            error "Timing failed ($delay): see output/timing.rpt"
        }
    }
    set severe [get_drc_violations -quiet -filter {SEVERITY == Error || SEVERITY == {Critical Warning}}]
    if {[llength $severe]!=0} {error "Severe DRC: $severe"}
    write_debug_probes -force [file join $out lcd_top.ltx]
    set_property BITSTREAM.CONFIG.UNUSEDPIN Pullnone [current_design]
    write_bitstream -force [file join $out lcd_top.bit]
    puts "BUILD_PASS: live camera LeNet and split LCD"
    close_project
} message]} {puts stderr $message; exit 1}
