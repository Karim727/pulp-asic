if { [info exists ::env(DESIGN_NAME)] } {
    current_design $::env(DESIGN_NAME)
} else {
    current_design cluster_domain
}

# -----------------------------------------------------------------------------
# 1. Clock Definition & Propagation
# -----------------------------------------------------------------------------
if { [info exists ::env(CLOCK_PERIOD)] } {
    set CLK_PER $::env(CLOCK_PERIOD)
} else {
    set CLK_PER 60.0
}
set REF_CLK_PER 10.0

# Used for cluster logic, gated clocks, and reset synchronizers
create_clock -name in_clk  -period $CLK_PER     [get_ports clk_i]

# Used for peripherals
create_clock -name ref_clk -period $REF_CLK_PER [get_ports ref_clk_i]

if { [info exists ::env(CLOCK_TRANSITION_CONSTRAINT)] } {
    set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [get_clocks {in_clk ref_clk}]
} else {
    set_clock_transition 0.15 [get_clocks {in_clk ref_clk}]
}

# In signoff STA, clock tree is synthesized and routed; propagate clock network delays
set_propagated_clock [all_clocks]

# Post-CTS signoff clock uncertainty accounts for clock jitter and margin
if { [info exists ::env(CLOCK_UNCERTAINTY_CONSTRAINT)] } {
    set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [get_clocks {in_clk ref_clk}]
} else {
    set_clock_uncertainty 0.25 [get_clocks {in_clk ref_clk}]
}

set_clock_groups -asynchronous -group {in_clk} -group {ref_clk}

# -----------------------------------------------------------------------------
# 2. Design Rules & Derating
# -----------------------------------------------------------------------------
if { [info exists ::env(TIME_DERATING_CONSTRAINT)] } {
    set derate [expr $::env(TIME_DERATING_CONSTRAINT) / 100.0]
    set_timing_derate -early [expr 1.0 - $derate]
    set_timing_derate -late  [expr 1.0 + $derate]
} else {
    set_timing_derate -early 0.95
    set_timing_derate -late  1.05
}

# -----------------------------------------------------------------------------
# 3. False Paths (Asynchronous Reset & Sync Chains)
# -----------------------------------------------------------------------------
# Asynchronous active-low reset (async assert, sync deassert in rstgen)
set_false_path -from [get_ports rst_ni]
set_false_path -to   [get_pins -quiet */RESET_B]
set_false_path -to   [get_pins -quiet */SET_B]
set_false_path -through [get_nets -quiet *dbg_irq_sync.rstn_i]

# -----------------------------------------------------------------------------
# 4. Synchronous Interface Delays & Loads
# -----------------------------------------------------------------------------
if { [info exists ::env(IO_DELAY_CONSTRAINT)] } {
    set io_pct [expr $::env(IO_DELAY_CONSTRAINT) / 100.0]
} else {
    set io_pct 0.20
}
set input_delay  [expr $io_pct * $CLK_PER]
set output_delay [expr $io_pct * $CLK_PER]

set sync_inputs [get_ports {
    dma_pe_evt_ack_i
    dma_pe_irq_ack_i
    pf_evt_ack_i
    dbg_irq_valid_i[*]
}]
set_input_delay  $input_delay -clock [get_clocks in_clk] $sync_inputs
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_1 -pin X  $sync_inputs

set sync_outputs [get_ports {
    dma_pe_evt_valid_o
    dma_pe_irq_valid_o
    pf_evt_valid_o
    busy_o
}]
set_output_delay $output_delay -clock [get_clocks in_clk] $sync_outputs
set_load -pin_load 0.05 $sync_outputs

# -----------------------------------------------------------------------------
# 5. Asynchronous CDC Interfaces (Uncomment if constraining async AXI/events)
# -----------------------------------------------------------------------------
# set ASYNC_IN [get_ports {async_*_wptr_i async_*_data_i async_*_rptr_i}]
# set ASYNC_IN [add_to_collection $ASYNC_IN \
#     [filter_collection [get_ports async_cluster_events_*] {direction == in}]]
# set ASYNC_OUT [get_ports {async_*_rptr_o async_*_wptr_o async_*_data_o async_cluster_events_rptr_o}]
#
# set_false_path -hold -from $ASYNC_IN
# set_false_path -hold -to   $ASYNC_OUT
# set_max_delay $CLK_PER -datapath_only -from $ASYNC_IN       -to [all_registers]
# set_max_delay $CLK_PER -datapath_only -from [all_registers] -to $ASYNC_OUT
