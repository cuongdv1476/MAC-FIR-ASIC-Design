# EE3201 - Extended Module: constraints of the MAC (frame of Listing 1)
# Time in ns, capacitance in pF. The same file is read by Genus and Tempus.
#
# Filled in by run.sh: hvt1v0, period 5.000 ns, ff_hvt1v0.txt.

# ---------------------------------------------------------------- values
set T 5.000  ;# clock period
set TCQ_MAX 0.3860   ;# DFFRHQX1, IOPATH CK Q, slow library, larger of rise/fall
set TCQ_MIN 0.0860   ;# DFFRHQX1, IOPATH CK Q, fast library, smaller of rise/fall
set TSU 0.1840   ;# DFFRHQX1, SETUP, slow library, larger of rise/fall
set THOLD 0.0130   ;# DFFRHQX1, HOLD,  fast library, larger of rise/fall
set BUF_CIN 0.000175   ;# input capacitance of BUFX2, as Genus reports it (pF)
set BUF_CELL BUFX2HVT ;# BUFX2LVT on the LVT options

# ----------------------------------------------------------------- clock
create_clock -name clk -period $T [get_ports clk_i]
set_clock_uncertainty -setup 0.100 [get_clocks clk]
set_clock_uncertainty -hold  0.020 [get_clocks clk]
set_clock_transition 0.050 [get_clocks clk]

# ---------------------- inputs: every input except the clock, rst_ni included
set in_ports [remove_from_collection [all_inputs] [get_ports clk_i]]
set_input_delay -max [expr {$TCQ_MAX + 0.050}] -clock clk $in_ports
set_input_delay -min $TCQ_MIN -clock clk $in_ports
set_driving_cell -lib_cell $BUF_CELL $in_ports

# --------------------------------------------------------------- outputs
set_output_delay -max [expr {$TSU + 0.050}] -clock clk [all_outputs]
set_output_delay -min [expr {-$THOLD}] -clock clk [all_outputs]
set_load [expr {4 * $BUF_CIN}] [all_outputs]

# ---- asynchronous reset: ideal before layout, with its own minimum input delay
set_ideal_network [get_ports rst_ni]
set_input_delay -min [expr {$TCQ_MIN + 0.050}] -clock clk [get_ports rst_ni]

# coefficients come from static registers (Section 6.3)
set_false_path -from [get_ports coef_dat_i*]
