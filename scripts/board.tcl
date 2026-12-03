set root [file normalize [file join [file dirname [info script]] ..]]
if {[catch {
    lassign $argv action image
    if {$image ni {prebuilt rebuilt}} {error "Expected prebuilt or rebuilt"}
    if {$action ni {program check length}} {error "Expected program, check or length"}
    set out [file join $root output captures $image]
    file mkdir $out
    set images [expr {$image eq "prebuilt" ? "prebuilt" : "output"}]
    set bit [file join $root $images lcd_top.bit]
    set probes [file join $root $images lcd_top.ltx]
    open_hw_manager
    connect_hw_server -url localhost:3121
    set targets [get_hw_targets]
    if {[llength $targets]!=1} {error "Expected one JTAG target, found: $targets"}
    open_hw_target [lindex $targets 0]
    set devices [get_hw_devices -filter {PART == xc7z020}]
    if {[llength $devices]!=1} {error "Expected one XC7Z020, found: [get_hw_devices]"}
    set dev [lindex $devices 0]
    current_hw_device $dev
    set_property PROBES.FILE $probes $dev
    set_property FULL_PROBES.FILE $probes $dev
    if {$action eq "program"} {
        set_property PROGRAM.FILE $bit $dev
        program_hw_devices $dev
        puts "PROGRAMMED: XC7Z020 volatile camera classifier"
    }
    refresh_hw_device $dev
    set ila [get_hw_ilas -of_objects $dev]
    if {[llength $ila]!=1} {error "Expected one ILA; found $ila"}
    if {$action eq "length"} {
        set probe [get_hw_probes -of_objects $ila -filter {NAME =~ *spi_debug_sampled_bits*}]
        if {[llength $probe]!=1} {error "SPI length probe missing: $probe"}
        set_property TRIGGER_COMPARE_VALUE {eq16'h5100} $probe
        run_hw_ila $ila
        wait_on_hw_ila -timeout 12 $ila
        set data [upload_hw_ila_data $ila]
        write_hw_ila_data -force -csv_file [file join $out full_packet.csv] $data
    } else {
      for {set n 0} {$n<3} {incr n} {
        after 2500
        run_hw_ila -trigger_now $ila
        wait_on_hw_ila -timeout 10 $ila
        set data [upload_hw_ila_data $ila]
        write_hw_ila_data -force -csv_file [file join $out capture_${n}.csv] $data
      }
    }
    close_hw_manager
} message opts]} {puts stderr [dict get $opts -errorinfo]; exit 1}
