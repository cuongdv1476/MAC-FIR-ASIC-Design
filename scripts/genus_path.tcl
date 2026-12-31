# Genus, for Q3: time the finished netlist again at the signoff period and report
# the path with the start and end point that Tempus found.
# Environment set by run.sh: LIB NETLIST SDC OUT FROM TO
read_libs $::env(LIB)
read_netlist $::env(NETLIST) -top mac
catch { init_design }
read_sdc $::env(SDC)
report_timing -max_paths 1 > $::env(OUT)/genus_worst.rpt
report_timing -from $::env(FROM) -to $::env(TO) > $::env(OUT)/genus_same_path.rpt
exit
