# Tempus: signoff of the Genus netlist, after signoff.tcl of the course kit.
# MODE late : slow library, setup and recovery
# MODE early: fast library, hold and removal
# Environment set by run.sh: MODE LIB NETLIST SDC OUT LOOPS
set m $::env(MODE)
set d $::env(OUT)

read_libs $::env(LIB)
read_netlist $::env(NETLIST) -top mac
read_sdc $::env(SDC)
init_design
update_timing

check_timing -verbose > $d/check_timing_$m.rpt
if {$m eq "late"} {
  report_timing -late -max_paths 5 > $d/setup.rpt
  report_timing -check_type recovery -max_paths 5 > $d/recovery.rpt
  # Q2: one iteration of the accumulator loop
  set i 0
  foreach p $::env(LOOPS) {
    incr i
    if {[catch {
      set r [get_cells $p]
      report_timing -late -from $r -to $r -max_paths 1 > $d/loop$i.rpt
    } msg]} { puts "LOOP $p: $msg" }
  }
  catch { write_sdf $d/mac_tempus.sdf }
} else {
  report_timing -early -max_paths 5 > $d/hold.rpt
  report_timing -check_type removal -max_paths 5 > $d/removal.rpt
}
report_constraint -all_violators > $d/all_violators_$m.rpt
report_analysis_summary > $d/analysis_summary_$m.rpt
puts "STA_DONE $m"
exit
