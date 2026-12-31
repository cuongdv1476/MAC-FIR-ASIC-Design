# Genus: map the bench to DFFRHQX1 and write its SDF. Environment: LIB SDC OUT
read_libs $::env(LIB)
read_hdl -language sv scripts/ff_bench.sv
elaborate ff_bench

# only DFFRHQX1 may be used as a flip-flop
set_db [get_db lib_cells -if {.base_name == *DFF*}] .dont_use true
set_db [get_db lib_cells -if {.base_name == DFFRHQX1*}] .dont_use false
set_db use_scan_seqs_for_non_dft false

read_sdc $::env(SDC)
syn_generic
syn_map
report_timing > $::env(OUT)/timing.rpt
write_hdl > $::env(OUT)/ff_bench.v
write_sdf -timescale ns -setuphold split -recrem split > $::env(OUT)/ff_bench.sdf
exit
