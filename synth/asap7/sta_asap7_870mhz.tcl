# ==============================================================================
# OpenROAD Static Timing Analysis - Find Fmax on ASAP7 7nm FinFET (RVT)
# ==============================================================================

read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7_tech_1x_201209.lef
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_R_1x_220121a.lef

read_liberty pdk/asap7/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

read_verilog synth/asap7/tpu_v4_core_asap7_netlist.v
link_design tpu_v4_core

source /OpenROAD-flow-scripts/flow/platforms/asap7/setRC.tcl

set_units -time ps -capacitance fF -resistance kOhm -voltage V -current mA -power pW

# Target: 1150 ps (870 MHz)
create_clock -name clk -period 1150 [get_ports clk]

set_max_fanout 16 [current_design]
buffer_ports
repair_design -pre_placement
repair_timing -setup

set_input_delay -clock clk 150 [all_inputs -no_clocks]
set_output_delay -clock clk 150 [all_outputs]

puts "\n======================================================="
puts "STA REPORT AT 870 MHz (Clock Period = 1150 ps)"
puts "=======================================================\n"

report_checks -path_delay min_max -fields {slew cap input nets fanout} -digits 3
report_worst_slack -max
report_worst_slack -min
report_tns

puts "\n======================================================="
puts "REGISTER-TO-REGISTER TIMING (CORE CRITICAL PATH)"
puts "=======================================================\n"
report_checks -from [all_registers] -to [all_registers] -digits 3

puts "\n======================================================="
puts "POWER DISSIPATION ESTIMATION"
puts "=======================================================\n"
report_power

exit

