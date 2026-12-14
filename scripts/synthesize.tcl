# Non-interactive Vivado flow for vibration_top (out-of-context IP synthesis, optional place and route).
#
# Usage (from the repository root; create the build directory first so Vivado can open its log):
#   mkdir -p build/synth/L4
#   vivado -mode batch -nojournal -log build/synth/L4/vivado.log -source scripts/synthesize.tcl \
#          -tclargs -lanes 4 -part xc7z020clg400-1 -period 10.0 -fifo_depth 4 -build build/synth/L4 -impl 1 -publish 1
#
# Options (all optional): -lanes 1|4|16 (default 4), -part (default xc7z020clg400-1, PYNQ-Z2),
# -period ns (default 10.0), -fifo_depth (default 4), -build DIR (default build/synth/L<lanes>),
# -impl 0|1 run opt/place/route and routed reports (default 0), -publish 0|1 copy the final
# timing and utilization reports to results/synthesis/{timing,utilization}.rpt (default 0).
# Raw outputs stay in the build directory; summary.txt there lists the key numbers.

set script_dir [file dirname [file normalize [info script]]]
set repo [file dirname $script_dir]

array set opt [list lanes 4 part xc7z020clg400-1 period 10.0 fifo_depth 4 build "" impl 0 publish 0 hold_opt 0]
for {set i 0} {$i < [llength $argv]} {incr i 2} {
    set key [string trimleft [lindex $argv $i] "-"]
    if {![info exists opt($key)] || $i + 1 >= [llength $argv]} {
        error "synthesize.tcl: bad option '[lindex $argv $i]'"
    }
    set opt($key) [lindex $argv [expr {$i + 1}]]
}
if {[lsearch -exact {1 4 16} $opt(lanes)] < 0} { error "synthesize.tcl: -lanes must be 1, 4 or 16" }
if {$opt(build) eq ""} { set opt(build) [file join $repo build synth "L$opt(lanes)"] }
set build [file normalize $opt(build)]
file mkdir $build

# The FIR ROMs use $readmemh("low.mem"/"high.mem") relative to the working directory.
foreach f {low.mem high.mem} {
    file copy -force [file join $repo model $f] [file join $build $f]
}
cd $build

foreach s {stream_fifo.sv fir_engine.sv energy_accumulator.sv axis_input.sv axis_output.sv vibration_top.sv} {
    read_verilog -sv [file join $repo rtl $s]
}
if {[catch {read_mem [list [file join $build low.mem] [file join $build high.mem]]} msg]} {
    puts "NOTE: read_mem skipped ($msg); taps resolve from the working directory $build"
}

# One clock; every other port is constrained against it so no I/O path is left unconstrained.
set xdc [file join $build constraints.xdc]
set fh [open $xdc w]
puts $fh "create_clock -name clk -period $opt(period) \[get_ports clk\]"
puts $fh "set_input_delay -clock clk 0.000 \[get_ports -filter {DIRECTION == IN && NAME != clk}\]"
puts $fh "set_output_delay -clock clk 0.000 \[all_outputs\]"
close $fh
read_xdc $xdc

synth_design -top vibration_top -part $opt(part) -mode out_of_context \
    -generic LANES=$opt(lanes) -generic FIFO_DEPTH=$opt(fifo_depth)
write_checkpoint -force [file join $build post_synth.dcp]

proc utilization_numbers {rpt} {
    set fh [open $rpt r]
    set text [read $fh]
    close $fh
    set out {}
    foreach {label pattern} {
        LUT  {\|\s*Slice LUTs\*?\s*\|\s*([0-9]+)}
        FF   {\|\s*Slice Registers\s*\|\s*([0-9]+)}
        DSP  {\|\s*DSPs\s*\|\s*([0-9]+)}
        BRAM {\|\s*Block RAM Tile\s*\|\s*([0-9.]+)}
    } {
        if {[regexp $pattern $text -> value]} { lappend out $label $value } else { lappend out $label n/a }
    }
    return $out
}

proc slack_of {kind} {
    set paths [get_timing_paths -max_paths 1 -nworst 1 -$kind]
    if {[llength $paths] == 0} { return n/a }
    return [get_property SLACK [lindex $paths 0]]
}

proc write_reports {stage build} {
    report_timing_summary -delay_type min_max -max_paths 10 -report_unconstrained -check_timing_verbose \
        -file [file join $build timing_$stage.rpt]
    report_utilization -file [file join $build utilization_$stage.rpt]
    report_utilization -hierarchical -file [file join $build utilization_hier_$stage.rpt]
    check_timing -verbose -file [file join $build check_timing_$stage.rpt]
}

write_reports synth $build
catch {report_clocks -file [file join $build clocks.rpt]}
catch {report_drc -file [file join $build drc_synth.rpt]}

set lines {}
lappend lines "vivado: [version -short]"
lappend lines "part: $opt(part)  clock period: $opt(period) ns  LANES: $opt(lanes)  FIFO_DEPTH: $opt(fifo_depth)"
set design_name vibration_top
catch {set design_name [current_design]}
lappend lines "design: $design_name  top: vibration_top  mode: out_of_context"
foreach inst {u_fir_lo u_fir_hi u_acc_lo u_acc_hi u_fifo_lo u_fifo_hi u_input u_output} {
    set cell [get_cells -quiet $inst]
    if {[llength $cell] == 0} {
        lappend lines "instance $inst: NOT FOUND (flattened or optimized away)"
    } else {
        lappend lines "instance $inst: [get_property REF_NAME $cell]"
    }
}
lappend lines "DSP48 cells: [llength [get_cells -hier -filter {REF_NAME =~ DSP48*}]]  RAMB cells: [llength [get_cells -hier -filter {REF_NAME =~ RAMB*}]]"
set wns [slack_of setup]
lappend lines "post-synthesis estimate: WNS $wns ns, WHS [slack_of hold] ns, utilization [utilization_numbers [file join $build utilization_synth.rpt]]"
if {$wns ne "n/a"} {
    lappend lines [format "post-synthesis Fmax estimate: %.1f MHz" [expr {1000.0 / ($opt(period) - $wns)}]]
}
set final synth

if {$opt(impl)} {
    opt_design
    place_design
    if {$opt(hold_opt)} { phys_opt_design -directive ExploreWithAggressiveHoldFix }
    route_design
    write_checkpoint -force [file join $build post_route.dcp]
    write_reports routed $build
    set wns [slack_of setup]
    lappend lines "post-route: WNS $wns ns, WHS [slack_of hold] ns, utilization [utilization_numbers [file join $build utilization_routed.rpt]]"
    if {$wns ne "n/a"} {
        lappend lines [format "post-route Fmax: %.1f MHz" [expr {1000.0 / ($opt(period) - $wns)}]]
    }
    set final routed
}

set fh [open [file join $build summary.txt] w]
foreach l $lines { puts $fh $l; puts $l }
close $fh

if {$opt(publish)} {
    set dest [file join $repo results synthesis]
    file copy -force [file join $build timing_$final.rpt] [file join $dest timing.rpt]
    file copy -force [file join $build utilization_$final.rpt] [file join $dest utilization.rpt]
    puts "published $final reports to $dest"
}
