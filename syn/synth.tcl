# Non-project out-of-context Vivado synthesis script for multi-port-memories
# Usage:
#   vivado -mode batch -nojournal -nolog -source syn/synth.tcl \
#     -tclargs <top> <part> <width> <depth> <ports> <clk_ns> <out_dir> [use_xpm] [run_impl]
#
# <ports> is a number of ports or, for asymmetric memories, a port mix such as 2f2w2r (2 full, 2 write-only
# and 2 read-only ports).

set top      [expr {$argc > 0 ? [lindex $argv 0] : "xor_bram_memory_pipelined"}]
set asymmetric [string match "*asymmetric*" $top]
set part     [expr {$argc > 1 ? [lindex $argv 1] : "xcvu47p-fsvh2892-3-e"}]
set width    [expr {$argc > 2 ? [lindex $argv 2] : 32}]
set depth    [expr {$argc > 3 ? [lindex $argv 3] : 1024}]
set ports    [expr {$argc > 4 ? [lindex $argv 4] : ($asymmetric ? "2f2w2r" : 4)}]
set clk_ns   [expr {$argc > 5 ? [lindex $argv 5] : 2.5}]
set out_dir  [expr {$argc > 6 ? [lindex $argv 6] : "syn/out/${top}_${ports}p"}]
set use_xpm  [expr {$argc > 7 ? [lindex $argv 7] : ([info exists ::env(MPM_USE_XPM)] ? $::env(MPM_USE_XPM) : 0)}]
set run_impl [expr {$argc > 8 ? [lindex $argv 8] : ([info exists ::env(MPM_RUN_IMPL)] ? $::env(MPM_RUN_IMPL) : 0)}]

if {$asymmetric} {
  if {![regexp {^(\d+)f(\d+)w(\d+)r$} $ports -> full_ports write_ports read_ports]} {
    puts "ERROR: $top needs a port mix such as 2f2w2r (2 full, 2 write-only and 2 read-only ports), not '$ports'."
    exit 1
  }
  set port_args [list -generic FULL_PORTS=$full_ports -generic WRITE_PORTS=$write_ports -generic READ_PORTS=$read_ports]
} else {
  if {![string is digit -strict $ports]} {
    puts "ERROR: $top needs a number of ports, not '$ports'."
    exit 1
  }
  set port_args [list -generic PORTS=$ports]
}

if {[llength [get_parts -quiet $part]] == 0} {
  set fallback_part "xc7a200tiffg1156-1L"
  if {[llength [get_parts -quiet $fallback_part]] > 0} {
    puts "WARNING: Requested part '$part' is not installed in this Vivado instance; falling back to '$fallback_part'."
    set resolved_part $fallback_part
  } else {
    puts "ERROR: Requested part '$part' and fallback part '$fallback_part' are not installed in this Vivado instance."
    exit 1
  }
} else {
  set resolved_part $part
}

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file dirname $script_dir]

create_project -in_memory -part $resolved_part
set_property XPM_LIBRARIES {XPM_MEMORY} [current_project]

set manifest_path [file join $repo_root rtl mpm.f]
set fp [open $manifest_path r]
while {[gets $fp raw_line] >= 0} {
  set line [string trim $raw_line]
  if {$line eq "" || [string match "#*" $line]} {
    continue
  }
  read_verilog -sv [file join $repo_root $line]
}
close $fp

read_verilog -sv [file join $repo_root rtl simple_dual_port_memory_xilinx.sv]

set syn_wrapper [file join $repo_root syn "${top}.sv"]
if {[file exists $syn_wrapper]} {
  read_verilog -sv $syn_wrapper
}

auto_detect_xpm

set generic_args [list -generic WIDTH=$width -generic DEPTH=$depth {*}$port_args]
set xpm_tops [list xor_memory xor_bram_memory_pipelined xor_asymmetric_memory xor_bram_memory_pipelined_syn]
if {[lsearch -exact $xpm_tops $top] >= 0} {
  lappend generic_args -generic USE_XPM=$use_xpm
} else {
  set use_xpm "N/A"
}

synth_design -top $top -part $resolved_part -mode out_of_context {*}$generic_args
# The clock is created after synthesis because a tight one makes Vivado move some block RAMs into LUTs,
# which would make the reported area depend on <clk_ns>.
set clocks [list clk]
if {[llength [get_ports -quiet clk_mem]] > 0} {
  # multi_pumped_memory's second clock. Its period has to fit into the period of clk an exact number of times.
  set pump [expr {($ports + 1) / 2}]
  set clk_mem_ns [format "%.3f" [expr {double($clk_ns) / $pump}]]
  set clk_ns [format "%.3f" [expr {$clk_mem_ns * $pump}]]
  create_clock -name clk_mem -period $clk_mem_ns [get_ports clk_mem]
  lappend clocks clk_mem
}
create_clock -name clk -period $clk_ns [get_ports clk]

if {$run_impl == 1} {
  opt_design
  place_design
  route_design
}

file mkdir $out_dir
report_utilization -file [file join $out_dir utilization.rpt]
report_timing_summary -delay_type max -max_paths 5 -file [file join $out_dir timing_summary.rpt]

set timing_paths [get_timing_paths -max_paths 1 -setup -quiet]
set wns ""
if {[llength $timing_paths] > 0} {
  set wns [get_property SLACK $timing_paths]
}

# Fmax is that of clk. It has to meet the setup paths and also the minimum clock period of the RAMs, which slack
# leaves out. With a second clock, a path or RAM may have only part of the period of clk, so its time is scaled up.
set period_ns 0
foreach from $clocks {
  foreach to $clocks {
    foreach path [get_timing_paths -from [get_clocks $from] -to [get_clocks $to] -max_paths 1 -setup -quiet] {
      set requirement_ns [get_property REQUIREMENT $path]
      set path_ns [expr {$requirement_ns - [get_property SLACK $path]}]
      set period_ns [expr {max($period_ns, $path_ns * $clk_ns / $requirement_ns)}]
    }
  }
}
if {$wns eq ""} {
  set wns "N/A"
}
set min_period_ns "N/A"
foreach clock $clocks {
  set pulse_width_report [report_pulse_width -min_period -clocks [get_clocks $clock] -return_string]
  if {[regexp -line {^Min Period\s+\S+\s+\S+\s+\S+\s+([\d.]+)} $pulse_width_report -> clock_min_period_ns]} {
    set scaled_ns [expr {$clock_min_period_ns * $clk_ns / [get_property PERIOD [get_clocks $clock]]}]
    set min_period_ns [expr {$min_period_ns eq "N/A" ? $scaled_ns : max($min_period_ns, $scaled_ns)}]
    set period_ns [expr {max($period_ns, $min_period_ns)}]
  }
}
set fmax_mhz "N/A"
if {$period_ns > 0} {
  set fmax_mhz [format "%.2f" [expr {1000.0 / $period_ns}]]
}

set summary_lines [list \
  "top:           $top" \
  "part:          $resolved_part" \
  "width:         $width" \
  "depth:         $depth" \
  "ports:         $ports" \
  "use_xpm:       $use_xpm" \
  "clk_ns:        $clk_ns" \
  "wns_ns:        $wns" \
  "min_period_ns: $min_period_ns" \
  "fmax_mhz:      $fmax_mhz" \
]

set summary_text [join $summary_lines "\n"]
set summary_fp [open [file join $out_dir summary.txt] w]
puts $summary_fp $summary_text
close $summary_fp

puts "=== Synthesis Summary ==="
puts $summary_text
