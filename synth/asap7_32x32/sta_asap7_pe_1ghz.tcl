# ==============================================================================
# OpenROAD Static Timing Analysis - 1.0 GHz Multi-VT Timing Closure on ASAP7
# PDK: ASAP7 7nm FinFET (RVT + LVT Dual-VT Optimization)
# Target Clock: 1000 ps (1.000 GHz)
# ==============================================================================

# 1. Read Technology & Standard Cell LEFs (RVT & LVT)
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7_tech_1x_201209.lef
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_R_1x_220121a.lef
read_lef /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_L_1x_220121a.lef

# 2. Read Liberty Files for RVT
read_liberty pdk/asap7/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

# 3. Read Liberty Files for LVT (High-Performance Critical Path Boosting)
read_liberty pdk/asap7/lib/asap7sc7p5t_SIMPLE_LVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_INVBUF_LVT_TT_nldm_220122.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_OA_LVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_AO_LVT_TT_nldm_211120.lib
read_liberty pdk/asap7/lib/asap7sc7p5t_SEQ_LVT_TT_nldm_220123.lib

# 4. Read Synthesized Gate-Level Netlist
read_verilog synth/asap7_32x32/tpu_v4_pe_asap7_netlist.v
link_design tpu_v4_pe

# 5. Set FinFET Interconnect Parasitics
source /OpenROAD-flow-scripts/flow/platforms/asap7/setRC.tcl

set_units -time ps -capacitance fF -resistance kOhm -voltage V -current mA -power pW

# Clock Target: 1000 ps (1.00 GHz)
create_clock -name clk -period 1000 [get_ports clk]

# Fanout limit & Pre-placement buffering
set_max_fanout 16 [current_design]
buffer_ports
repair_design -pre_placement

# Timing Optimization with Multi-VT swapping (RVT -> LVT for critical paths)
repair_timing -setup -verbose

set_input_delay -clock clk 150 [all_inputs -no_clocks]
set_output_delay -clock clk 150 [all_outputs]

puts "\n======================================================="
puts "STA REPORT AT 1.0 GHz (MULTI-VT 7nm FinFET)"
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
puts "POWER DISSIPATION ESTIMATION AT 1.0 GHz"
puts "=======================================================\n"
report_power

exit

