# EE3201 - Extended Module: constraints of the MAC (frame of Listing 1)
# Time in ns, capacitance in pF. The same file is read by Genus and Tempus.
#
# This is the frame. "bash run.sh ff <option>" measures the FILL values, and the
# scripts write one filled copy per option and period into constraints/run/.
# To use it by hand, replace every FILL; until then the tool stops on purpose.

# ---------------------------------------------------------------- values
set T        5.000  ;# clock period
set TCQ_MAX  FILL   ;# DFFRHQX1, IOPATH CK Q, slow library, larger of rise/fall
set TCQ_MIN  FILL   ;# DFFRHQX1, IOPATH CK Q, fast library, smaller of rise/fall
set TSU      FILL   ;# DFFRHQX1, SETUP, slow library, larger of rise/fall
set THOLD    FILL   ;# DFFRHQX1, HOLD,  fast library, larger of rise/fall
set BUF_CIN  FILL   ;# input capacitance of BUFX2, as Genus reports it (pF)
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
