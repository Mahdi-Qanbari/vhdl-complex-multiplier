# Out-of-context synthesis + place & route of the complex multipliers.
# No board is needed: only the part number of the Z-turn's Zynq-7020
# (xc7z020clg400-1: 220 DSP48E1, 53,200 LUTs).
#
# Run from any directory (Linux or Windows):
#   vivado -mode batch -source syn/run_vivado.tcl                     ;# all 5 configs, Z-turn 7020
#   vivado -mode batch -source syn/run_vivado.tcl -tclargs <other part>  ;# optional override
#
# Reports go to syn/reports/<design>_<out_width>/. Then run
#   python syn/collect_results.py
# to build results/results.csv and the Markdown table for the README.

set part [expr {[llength $argv] > 0 ? [lindex $argv 0] : "xc7z020clg400-1"}]
set here [file dirname [file normalize [info script]]]
set rtl  [file normalize [file join $here .. rtl]]

set configs {
  {cmul_4m 16}
  {cmul_4m 17}
  {cmul_4m_nopipe 17}
  {cmul_3m 16}
  {cmul_3m 17}
}

read_vhdl -vhdl2008 [list \
  [file join $rtl cmul_pkg.vhd] \
  [file join $rtl cmul_4m.vhd] \
  [file join $rtl cmul_4m_nopipe.vhd] \
  [file join $rtl cmul_3m.vhd]]
read_xdc -mode out_of_context [file join $here cmul_ooc.xdc]

foreach cfg $configs {
  lassign $cfg top out_width
  set out [file join $here reports ${top}_${out_width}]
  file mkdir $out
  puts "===== $top, G_OUT_WIDTH=$out_width, part $part ====="

  synth_design -top $top -part $part -mode out_of_context \
    -generic G_OUT_WIDTH=$out_width
  report_utilization -file [file join $out synth_utilization.rpt]

  opt_design
  place_design
  phys_opt_design
  route_design

  report_utilization    -file [file join $out utilization.rpt]
  report_timing_summary -file [file join $out timing_summary.rpt]
  report_timing -max_paths 5 -file [file join $out critical_paths.rpt]
  report_utilization -hierarchical -file [file join $out utilization_hier.rpt]

  set fh [open [file join $out run_info.txt] w]
  puts $fh "design=$top"
  puts $fh "out_width=$out_width"
  puts $fh "part=$part"
  puts $fh "period_ns=[get_property PERIOD [get_clocks clk]]"
  puts $fh "vivado=[version -short]"
  close $fh

  close_design
}
puts "Done. Now run: python syn/collect_results.py"
