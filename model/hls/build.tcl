set root [file normalize [file join [file dirname [info script]] ..]]
set top $::env(LENET_TOP)
if {$top ni {lenet lenet_tail}} {error "Invalid top"}
cd [file join $root build]
open_project -reset $top
set_top $top
set flags "-I[file join $root generated] -std=c++11"
add_files [file join $root hls lenet.cpp] -cflags $flags
if {$top eq "lenet_tail"} {append flags " -DTAIL_TEST"}
add_files -tb [file join $root hls tb.cpp] -cflags $flags
open_solution -reset solution -flow_target vivado
set_part xc7z020clg400-2
create_clock -period 20
csim_design
csynth_design
export_design -format ip_catalog -vendor user.org -version 1.0
cosim_design -rtl verilog -tool xsim
exit
