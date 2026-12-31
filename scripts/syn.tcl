# Genus: one synthesis run. Environment set by run.sh:
#   TOP RTL LIB SDC OUT NET, and KEEP: modules that must stay separate
set out $::env(OUT)

read_libs $::env(LIB)
read_hdl -language sv [split $::env(RTL)]
elaborate $::env(TOP)
check_design -unresolved > $out/check_design.rpt

# no scan flip-flops: there is no test flow (Section 4.3)
set_db [get_db lib_cells -if {.base_name == SDFF*}] .dont_use true
set_db use_scan_seqs_for_non_dft false

# keep the blocks of the filter, so that report_area shows each of them
foreach m $::env(KEEP) { set_db [get_db modules $m] .ungroup_ok false }

read_sdc $::env(SDC)
check_timing_intent -verbose > $out/check_timing_intent.rpt

syn_generic
report_dp > $out/dp.rpt                ;# Q10: only before mapping
syn_map
syn_opt

report_timing -max_paths 5 > $out/timing.rpt
report_area                > $out/area.rpt
report_power               > $out/power.rpt
report_gates               > $out/gates.rpt
report_qor                 > $out/qor.rpt

write_hdl > $::env(NET).v
write_sdc > $::env(NET).sdc
write_sdf -timescale ns -setuphold split -recrem split > $::env(NET).sdf
puts "SYN_DONE"
exit
