# ==============================================================================
# OpenROAD Static Timing Analysis & Timing Optimization for TPU v4 on ASAP7
# ==============================================================================

# 1. Read Technology & Standard Cell LEFs
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7_tech_1x_201209.lef
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_R_1x_220121a.lef

# 2. Read Liberty Files (RVT TT 0.70V 25C)
read_liberty pdk/asap7/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

# 3. Read Synthesized Gate-Level Netlist
read_verilog synth/asap7/tpu_v4_core_asap7_netlist.v
link_design tpu_v4_core

# 4. Set RC parasitics for ASAP7 FinFET interconnect
source /OpenROAD-flow-scripts/flow/platforms/asap7/setRC.tcl

# 5. Define Clock & Constraints (time unit in ps)
set_units -time ps -capacitance fF -resistance kOhm -voltage V -current mA -power pW

# Clock: 1000 ps (1.0 GHz)
create_clock -name clk -period 1000 [get_ports clk]

# Constrain max fanout
set_max_fanout 16 [current_design]

# Buffer ports & Pre-placement repair
buffer_ports
repair_design -pre_placement

# Setup timing repair (resizing, buffering high-fanout nets)
repair_timing -setup -verbose

# Realistic I/O Delays
set_input_delay -clock clk 150 [all_inputs -no_clocks]
set_output_delay -clock clk 150 [all_outputs]

puts "\n======================================================="
puts "STA REPORT POST-TIMING OPTIMIZATION"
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
