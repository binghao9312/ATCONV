# ==============================================================================
# ATCONV 8-bit-wide single-clock stream - Synopsys DC for TSRI TSMC T18
#
# Default flow synthesizes the chip-level CHIP wrapper, including signal pads.
# Set SYNTH_WITH_PADS=0 for a core-only serial_atconv_top run.
#
# This script is based on the user-provided TSRI dc.tcl library location and
# output flow.  This version contains exactly one functional clock domain.  No
# settings are taken from the known-bad alumni synthesis scripts.
# ==============================================================================

set_app_var sh_continue_on_error false

proc print_stage {stage_name} {
	echo ""
	echo "========================================================================"
	echo "STAGE: $stage_name"
	echo "TIME : [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
	echo "========================================================================"
}

proc print_setting {setting_name setting_value} {
	echo [format "CONFIG: %-26s = %s" $setting_name $setting_value]
}

# ------------------------------------------------------------------------------
# 0. User-adjustable design assumptions
# ------------------------------------------------------------------------------
set CLK_PERIOD             15.0  ;# ns, 66.67 MHz target
set CLK_UNCERTAINTY         0.20 ;# ns
set IO_INPUT_DELAY_MAX      2.00 ;# ns, relative to clk
set IO_INPUT_DELAY_MIN      0.00 ;# ns
set IO_OUTPUT_DELAY_MAX     2.00 ;# ns, relative to clk
set IO_OUTPUT_DELAY_MIN     0.00 ;# ns

# The V93000 ATE presents a confirmed 40 pF load at package outputs.  Apply it
# only when output pad cells are present.  Core-only outputs see a small
# pad-input placeholder and are not package-level timing signoff.
set PACKAGE_OUTPUT_LOAD   40.0
set CORE_OUTPUT_LOAD       0.10

set SYNTH_WITH_PADS 1
if {[info exists env(SYNTH_WITH_PADS)]} {
	set SYNTH_WITH_PADS $env(SYNTH_WITH_PADS)
}

# Retiming is enabled by default for the core datapath only. Set the
# environment variable to 0 for an exact non-retimed A/B comparison.
set ENABLE_RETIMING 1
if {[info exists env(ENABLE_RETIMING)]} {
	set ENABLE_RETIMING $env(ENABLE_RETIMING)
}
if {$ENABLE_RETIMING ni {0 1}} {
	error "ENABLE_RETIMING must be 0 or 1, got: $ENABLE_RETIMING"
}

# Hold repair is enabled by default.  The main compile is setup-driven; this
# optional mapped incremental pass then inserts only the delay needed to repair
# min/hold paths without performing a second general optimization.
set ENABLE_HOLD_FIX 1
if {[info exists env(ENABLE_HOLD_FIX)]} {
	set ENABLE_HOLD_FIX $env(ENABLE_HOLD_FIX)
}
if {$ENABLE_HOLD_FIX ni {0 1}} {
	error "ENABLE_HOLD_FIX must be 0 or 1, got: $ENABLE_HOLD_FIX"
}

print_stage "CONFIGURATION"
print_setting "SYNTH_WITH_PADS"       $SYNTH_WITH_PADS
print_setting "ENABLE_RETIMING"       $ENABLE_RETIMING
print_setting "ENABLE_HOLD_FIX"       $ENABLE_HOLD_FIX
print_setting "CLK_PERIOD_NS"         $CLK_PERIOD
print_setting "CLK_FREQUENCY_MHZ"     [expr {1000.0 / $CLK_PERIOD}]
print_setting "CLK_UNCERTAINTY_NS"    $CLK_UNCERTAINTY
print_setting "IO_INPUT_DELAY_MAX_NS" $IO_INPUT_DELAY_MAX
print_setting "IO_OUTPUT_DELAY_MAX_NS" $IO_OUTPUT_DELAY_MAX
print_setting "PACKAGE_OUTPUT_LOAD"   $PACKAGE_OUTPUT_LOAD
print_setting "CORE_OUTPUT_LOAD"      $CORE_OUTPUT_LOAD

# ------------------------------------------------------------------------------
# 1. Project and T18 library paths
# ------------------------------------------------------------------------------
set SCRIPT_DIR   [file dirname [file normalize [info script]]]
set PROJECT_ROOT [file normalize [file join $SCRIPT_DIR ".."]]

# The local development tree uses rtl/, while the EDA Cloud upload package
# uses RTL/. Select the existing directory instead of depending on cwd.
set RTL_DIR [file join $PROJECT_ROOT "RTL"]
if {![file isdirectory $RTL_DIR]} {
	set RTL_DIR [file join $PROJECT_ROOT "rtl"]
}

# In the EDA Cloud phase layout this file is SYN/dc.tcl, so reports/results stay
# below SYN/. A non-phase local copy remains below build/dc_t18/.
if {[string equal -nocase [file tail $SCRIPT_DIR] "SYN"]} {
	set OUT_DIR $SCRIPT_DIR
} else {
	set OUT_DIR [file join $PROJECT_ROOT "build" "dc_t18"]
}
set REPORT_DIR   [file join $OUT_DIR "report"]
set RESULT_DIR   [file join $OUT_DIR "result"]

file mkdir $REPORT_DIR
file mkdir $RESULT_DIR

print_setting "PROJECT_ROOT" $PROJECT_ROOT
print_setting "REPORT_DIR"   $REPORT_DIR
print_setting "RESULT_DIR"   $RESULT_DIR

if {![info exists env(T18_DB_DIR)] || $env(T18_DB_DIR) eq ""} {
	error "T18_DB_DIR is required; point it to the authorized standard-cell DB directory."
}
set T18_DB_DIR [file normalize $env(T18_DB_DIR)]

set T18_STD_DB [file join $T18_DB_DIR "slow.db"]
if {![file exists $T18_STD_DB]} {
	error "T18 slow.db not found at $T18_STD_DB; set T18_DB_DIR to the authorized TSRI database directory."
}

# The link-only I/O timing DB is deliberately supplied by the environment;
# no foundry installation path is stored in this public source tree.
set T18_PAD_DB ""
if {$SYNTH_WITH_PADS} {
	if {![info exists env(T18_PAD_DB)] || $env(T18_PAD_DB) eq ""} {
		error "T18_PAD_DB is required when SYNTH_WITH_PADS=1."
	}
	set T18_PAD_DB [file normalize $env(T18_PAD_DB)]
	if {![file exists $T18_PAD_DB]} {
		error "T18 pad DB not found at the path supplied by T18_PAD_DB."
	}
}

print_stage "LIBRARY SETUP"
print_setting "T18_DB_DIR"  $T18_DB_DIR
print_setting "T18_STD_DB"  $T18_STD_DB
if {$T18_PAD_DB eq ""} {
	print_setting "T18_PAD_DB" "not loaded in core-only mode"
} else {
	print_setting "T18_PAD_DB" $T18_PAD_DB
}

set_app_var search_path [concat [list $RTL_DIR $T18_DB_DIR] $search_path]
set_app_var target_library [list $T18_STD_DB]

# Pad cells are link-only so DC cannot select I/O cells as internal logic.
set LINK_LIBS [list "*" $T18_STD_DB "dw_foundation.sldb"]
if {$T18_PAD_DB ne ""} {
	lappend LINK_LIBS $T18_PAD_DB
}
set_app_var link_library $LINK_LIBS
set_app_var synthetic_library [list "dw_foundation.sldb"]
set_app_var symbol_library [list "generic.sdb"]

set_app_var hdlin_translate_off_skip_text true
set_app_var edifout_netlist_only true
set_app_var verilogout_no_tri true
set_app_var bus_inference_style {%s[%d]}
set_app_var bus_naming_style {%s[%d]}
set_app_var hdlout_internal_busses true

# ------------------------------------------------------------------------------
# 2. Analyze and elaborate
# ------------------------------------------------------------------------------
set RTL_FILES [list \
	[file join $RTL_DIR "sync_serial_fifo.v"] \
	[file join $RTL_DIR "serial_command_decoder.v"] \
	[file join $RTL_DIR "serial_result_encoder.v"] \
	[file join $RTL_DIR "atconv_stream_core.v"] \
	[file join $RTL_DIR "serial_atconv_top.v"] \
]

if {$SYNTH_WITH_PADS} {
	lappend RTL_FILES [file join $RTL_DIR "CHIP.v"]
	set TOP "CHIP"
} else {
	set TOP "serial_atconv_top"
}

# Retiming and sequential output inversion require synthesis guidance for
# reliable Formality matching. Start recording before analyze/elaborate.
set SVF_FILE [file join $RESULT_DIR "${TOP}.svf"]
set_svf $SVF_FILE

foreach RTL_FILE $RTL_FILES {
	if {![file exists $RTL_FILE]} {
		error "RTL file not found: $RTL_FILE"
	}
}

print_stage "ANALYZE AND ELABORATE"
print_setting "TOP" $TOP
print_setting "SVF_FILE" $SVF_FILE
foreach RTL_FILE $RTL_FILES {
	echo "RTL_FILE: $RTL_FILE"
}

echo "COMMAND: analyze -format verilog <RTL_FILES>"
analyze -format verilog $RTL_FILES
echo "COMMAND: elaborate $TOP"
elaborate $TOP
current_design $TOP
echo "COMMAND: link"
link

echo "INFO: current_design = [get_object_name [current_design]]"
echo "INFO: linked libraries follow"
list_libs

if {$SYNTH_WITH_PADS} {
	set MISSING_PAD_REFS 0
	foreach PAD_REF {PDIDGZ PDO16CDG} {
		if {[sizeof_collection [get_lib_cells -quiet */$PAD_REF]] == 0} {
			echo "ERROR: signal-pad cell $PAD_REF is not present in link_library."
			set MISSING_PAD_REFS 1
		} else {
			echo "INFO: resolved signal-pad library cell $PAD_REF"
		}
	}
	if {$MISSING_PAD_REFS} {
		error "T18 pad library is missing. Set T18_PAD_DB to the authorized pad .db; do not continue with unresolved pad cells."
	}
}

print_stage "PRE-COMPILE DESIGN CHECK"
redirect -tee [file join $REPORT_DIR "00_check_design_precompile.rpt"] {
	check_design
}

# ------------------------------------------------------------------------------
# 3. Single-clock and I/O constraints
# ------------------------------------------------------------------------------
print_stage "APPLY CONSTRAINTS"
echo "INFO: The design has one functional clock domain named CLK."
create_clock -name CLK -period $CLK_PERIOD [get_ports clk]

set_clock_uncertainty $CLK_UNCERTAINTY [get_clocks CLK]
set_clock_transition 0.10 [get_clocks CLK]

# Clock trees are ideal during synthesis and are built during APR/CTS.
set_ideal_network [get_ports clk]
set_dont_touch_network [get_clocks CLK]

# The tester changes reset_n while clk is low. It feeds the first synchronizer
# stage, TX-FIFO/encoder clear pins, and decoder pixel-counter clear pins.
# Do not declare it false or ideal:
# the package path needs half-cycle input analysis, including the mapped
# clear-flop recovery/removal checks, as well as synchronizer setup/hold.
set RESET_INPUT_PORT [get_ports reset_n]
set SERIAL_INPUT_PORTS [get_ports \
	{serial_cs_n ad_sel data_in[*] data_in_valid}]
set SERIAL_OUTPUT_PORTS [get_ports {data_out[*] data_out_valid}]
set IRQ_OUTPUT_PORT [get_ports irq]
set SYNC_OUTPUT_PORTS [add_to_collection $SERIAL_OUTPUT_PORTS \
	$IRQ_OUTPUT_PORT]

# The external controller changes ad_sel/data_in while clk is low and the chip
# samples them on the following rising edge. The chip launches data_out on
# rising edges and the controller samples on the following falling edge. These
# are half-cycle external paths, while every functional register is posedge.
set_input_delay  -max $IO_INPUT_DELAY_MAX  -clock CLK -clock_fall $SERIAL_INPUT_PORTS
set_input_delay  -min $IO_INPUT_DELAY_MIN  -clock CLK -clock_fall $SERIAL_INPUT_PORTS
set_input_delay  -max $IO_INPUT_DELAY_MAX  -clock CLK -clock_fall $RESET_INPUT_PORT
set_input_delay  -min $IO_INPUT_DELAY_MIN  -clock CLK -clock_fall $RESET_INPUT_PORT
set_output_delay -max $IO_OUTPUT_DELAY_MAX -clock CLK -clock_fall $SERIAL_OUTPUT_PORTS
set_output_delay -min $IO_OUTPUT_DELAY_MIN -clock CLK -clock_fall $SERIAL_OUTPUT_PORTS
set_output_delay -max $IO_OUTPUT_DELAY_MAX -clock CLK $IRQ_OUTPUT_PORT
set_output_delay -min $IO_OUTPUT_DELAY_MIN -clock CLK $IRQ_OUTPUT_PORT

set_input_transition 1.0 \
	[get_ports {reset_n serial_cs_n ad_sel data_in[*] data_in_valid}]

if {$SYNTH_WITH_PADS} {
	set_load $PACKAGE_OUTPUT_LOAD $SYNC_OUTPUT_PORTS
	set SIGNAL_PAD_CELLS [get_cells -hierarchical -quiet -filter \
		{ref_name == PDIDGZ || ref_name == PDO16CDG}]
	if {[sizeof_collection $SIGNAL_PAD_CELLS] != 23} {
		error "Expected 23 signal-pad instances in CHIP, but found [sizeof_collection $SIGNAL_PAD_CELLS]."
	}
	set_dont_touch $SIGNAL_PAD_CELLS
} else {
	set_load $CORE_OUTPUT_LOAD $SYNC_OUTPUT_PORTS
}

set_operating_conditions -max_library slow -max slow
set_max_area 0

# Bound high-fanout functional controls before APR. In particular,
# pixel_step_q otherwise drives all 3,536 fixed-delay load-enable pins.
set_max_fanout 32 [current_design]

# Mark the two reset synchronizer flops and prevent retiming without blocking
# technology mapping. Applying set_dont_touch here would preserve the
# pre-compile generic SEQGEN cells in the emitted gate netlist.
set SYNC_REGS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *reset_sync*}]
if {[sizeof_collection $SYNC_REGS] != 2} {
	error "Expected exactly two reset_sync registers before compile, found [sizeof_collection $SYNC_REGS]."
}
set_attribute $SYNC_REGS async_reg true
set_dont_retime $SYNC_REGS true

echo "INFO: protected synchronizer cells = [sizeof_collection $SYNC_REGS]"

# Retiming is deliberately limited to atconv_stream_core. Decoder/FIFO/
# Encoder/IRQ/interface registers retain their verified cycle boundaries so
# the external fixed-cycle ATE protocol cannot be changed by synthesis.
set CORE_DESIGNS [get_designs -quiet atconv_stream_core]
set ALL_SEQ_CELLS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true}]
set CORE_SEQ_CELLS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true && full_name =~ *u_core*}]
set PROTECTED_SEQ_CELLS [remove_from_collection \
	$ALL_SEQ_CELLS $CORE_SEQ_CELLS]
set POOL_PIPELINE_REGS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true && \
	 (full_name =~ *u_core/pool_pair* || \
	  full_name =~ *u_core/pool_vertical* || \
	  full_name =~ *u_core/pool_max*)}]
set LINE_DELAY_REGS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true && full_name =~ *u_core/line_delay*}]
set INPUT_PIPELINE_REGS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true && \
	 (full_name =~ *u_core/pixel_step* || \
	  full_name =~ *u_core/pixel_data*)}]
set CONV_PIPELINE_REGS [get_cells -hierarchical -quiet -filter \
	{is_sequential == true && \
	 (full_name =~ *u_core/partial* || \
	  full_name =~ *u_core/conv_sum* || \
	  full_name =~ *u_core/negative_sum_q* || \
	  full_name =~ *u_core/positive_center_qq* || \
	  full_name =~ *u_core/relu*)}]

if {$ENABLE_RETIMING} {
	if {[sizeof_collection $CORE_DESIGNS] == 0} {
		error "Retiming requested, but design atconv_stream_core was not found."
	}
	if {[sizeof_collection $CORE_SEQ_CELLS] == 0} {
		error "Retiming requested, but no u_core sequential cells were found."
	}
	if {[sizeof_collection $POOL_PIPELINE_REGS] == 0} {
		error "Retiming requested, but pooling pipeline boundary registers were not found."
	}
	if {[sizeof_collection $LINE_DELAY_REGS] == 0} {
		error "Retiming requested, but fixed line-delay registers were not found."
	}
	if {[sizeof_collection $INPUT_PIPELINE_REGS] == 0} {
		error "Retiming requested, but pixel input pipeline registers were not found."
	}
	if {[sizeof_collection $CONV_PIPELINE_REGS] == 0} {
		error "Retiming requested, but convolution pipeline registers were not found."
	}

	set_dont_retime $PROTECTED_SEQ_CELLS true
	# Keep the two explicit pooling pipeline boundaries intact.  Moving these
	# registers can recreate the pool-row mux-to-output path they were added to cut.
	set_dont_retime $POOL_PIPELINE_REGS true
	# Preserve the exact 136/272 accepted-pixel tap distances and the local
	# FF-to-FF shift topology prepared for APR placement.
	set_dont_retime $LINE_DELAY_REGS true
	# Keep the decoder/state cone terminated before the line-delay enables.
	set_dont_retime $INPUT_PIPELINE_REGS true
	# Preserve the adder-tree / sum / subtract-ReLU pipeline cuts.
	set_dont_retime $CONV_PIPELINE_REGS true

	# Minimum-period-only avoids the later register-count reduction phase.
	# Multiclass preserves identifiable synchronous reset/enable behavior.
	# The threshold asks DC to keep optimizing paths down to the 15 ns target.
	set_optimize_registers true \
		-designs $CORE_DESIGNS \
		-minimum_period_only \
		-sync_transform multiclass \
		-async_transform dont_retime \
		-check_design \
		-print_critical_loop \
		-delay_threshold $CLK_PERIOD

	echo "INFO: retiming scope design       = atconv_stream_core"
	echo "INFO: retiming candidate registers = [sizeof_collection $CORE_SEQ_CELLS]"
	echo "INFO: retiming protected registers = [sizeof_collection $PROTECTED_SEQ_CELLS]"
	echo "INFO: protected pool pipeline regs = [sizeof_collection $POOL_PIPELINE_REGS]"
	echo "INFO: protected line-delay regs = [sizeof_collection $LINE_DELAY_REGS]"
	echo "INFO: protected input pipeline regs = [sizeof_collection $INPUT_PIPELINE_REGS]"
	echo "INFO: protected convolution pipeline regs = [sizeof_collection $CONV_PIPELINE_REGS]"
	echo "INFO: retiming delay threshold     = $CLK_PERIOD ns"
} else {
	echo "INFO: retiming disabled for baseline A/B run."
}

redirect -tee [file join $REPORT_DIR "00_retiming_setup.rpt"] {
	echo "ENABLE_RETIMING=$ENABLE_RETIMING"
	echo "CORE_DESIGN_COUNT=[sizeof_collection $CORE_DESIGNS]"
	echo "CORE_SEQ_CELLS=[sizeof_collection $CORE_SEQ_CELLS]"
	echo "PROTECTED_SEQ_CELLS=[sizeof_collection $PROTECTED_SEQ_CELLS]"
	echo "POOL_PIPELINE_REGS=[sizeof_collection $POOL_PIPELINE_REGS]"
	echo "LINE_DELAY_REGS=[sizeof_collection $LINE_DELAY_REGS]"
	echo "INPUT_PIPELINE_REGS=[sizeof_collection $INPUT_PIPELINE_REGS]"
	echo "CONV_PIPELINE_REGS=[sizeof_collection $CONV_PIPELINE_REGS]"
	if {$ENABLE_RETIMING} {
		echo "RETIME_MODE=optimize_registers_minimum_period_only"
		echo "RETIME_DELAY_THRESHOLD_NS=$CLK_PERIOD"
		echo "RETIME_SYNC_TRANSFORM=multiclass"
		echo "RETIME_ASYNC_TRANSFORM=dont_retime"
	} else {
		echo "RETIME_MODE=disabled"
	}
}

redirect -tee [file join $REPORT_DIR "00_clock_constraints.rpt"] {
	report_clock
}
redirect -tee [file join $REPORT_DIR "00_port_constraints.rpt"] {
	report_port -verbose
}

# ------------------------------------------------------------------------------
# 4. Compile
# ------------------------------------------------------------------------------
print_stage "COMPILE_ULTRA START"
uniquify
set_fix_multiple_port_nets -all -buffer_constants [get_designs *]
set_app_var compile_seqmap_enable_output_inversion true

if {$ENABLE_RETIMING} {
	echo "COMMAND: compile_ultra -no_autoungroup"
	echo "INFO: retiming is invoked by the scoped set_optimize_registers attribute."
} else {
	echo "COMMAND: compile_ultra -no_autoungroup"
}
compile_ultra -no_autoungroup
print_stage "COMPILE_ULTRA FINISHED"

if {$ENABLE_HOLD_FIX} {
	redirect -tee [file join $REPORT_DIR "00_timing_max_before_hold_fix.rpt"] {
		report_timing -delay_type max -significant_digits 6 -max_paths 10 -nosplit
	}
	redirect -tee [file join $REPORT_DIR "00_timing_min_before_hold_fix.rpt"] {
		report_timing -delay_type min -significant_digits 6 -max_paths 10 -nosplit
	}

	print_stage "INCREMENTAL HOLD-TIME REPAIR START"
	set_fix_hold [get_clocks CLK]
	redirect -tee [file join $REPORT_DIR "00_hold_fix_setup.rpt"] {
		echo "ENABLE_HOLD_FIX=$ENABLE_HOLD_FIX"
		echo "HOLD_FIX_COMMAND=compile -incremental_mapping -only_hold_time"
		report_clock -attributes
	}
	echo "COMMAND: compile -incremental_mapping -only_hold_time"
	compile -incremental_mapping -only_hold_time
	print_stage "INCREMENTAL HOLD-TIME REPAIR FINISHED"
} else {
	redirect -tee [file join $REPORT_DIR "00_hold_fix_setup.rpt"] {
		echo "ENABLE_HOLD_FIX=$ENABLE_HOLD_FIX"
		echo "HOLD_FIX_COMMAND=disabled"
	}
	echo "INFO: incremental hold-time repair is disabled."
}

set UNMAPPED_CELLS [get_cells -hierarchical -quiet -filter \
	{is_unmapped == true}]
set MAPPED_SYNC_REGS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *reset_sync* && is_sequential == true}]
redirect -tee [file join $REPORT_DIR "00_reset_sync_postcompile.rpt"] {
	echo "RESET_SYNC_CELL_COUNT=[sizeof_collection $MAPPED_SYNC_REGS]"
	foreach_in_collection SYNC_REG $MAPPED_SYNC_REGS {
		echo "RESET_SYNC_CELL=[get_attribute $SYNC_REG full_name] REF=[get_attribute $SYNC_REG ref_name] UNMAPPED=[get_attribute $SYNC_REG is_unmapped]"
	}
}
if {[sizeof_collection $MAPPED_SYNC_REGS] != 2} {
	error "Expected exactly two mapped reset_sync registers after compile, found [sizeof_collection $MAPPED_SYNC_REGS]."
}
redirect -tee [file join $REPORT_DIR "00_unmapped_cells_postcompile.rpt"] {
	echo "UNMAPPED_CELL_COUNT=[sizeof_collection $UNMAPPED_CELLS]"
	foreach_in_collection UNMAPPED_CELL $UNMAPPED_CELLS {
		echo "UNMAPPED_CELL=[get_attribute $UNMAPPED_CELL full_name] REF=[get_attribute $UNMAPPED_CELL ref_name]"
	}
}
if {[sizeof_collection $UNMAPPED_CELLS] != 0} {
	error "Post-compile design still contains unmapped cells; do not write a gate-level handoff netlist."
}

# v23 handoff stamp. POSTSIM uses this report to reject a stale pre-v23
# netlist after a source-only package is overlaid on an older work directory.
set FIFO_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_tx_fifo*}]
set FIFO_COUNT_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_tx_fifo*count*}]
set FIFO_WR_PTR_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_tx_fifo*wr_ptr* && is_sequential == true}]
set FIFO_RD_PTR_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_tx_fifo*rd_ptr* && is_sequential == true}]
set ENCODER_ACTIVE_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_encoder*active* && is_sequential == true}]
set ENCODER_BYTE_INDEX_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_encoder*byte_index* && is_sequential == true}]
set ENCODER_VALID_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_encoder*data_out_valid* && is_sequential == true}]
set DECODER_PIXEL_COUNT_CELLS [get_cells -hierarchical -quiet -filter \
	{full_name =~ *u_decoder*pixel_count* && is_sequential == true}]
set DECODER_PIXEL_COUNT_CLEAR_CELLS [filter_collection \
	$DECODER_PIXEL_COUNT_CELLS \
	{ref_name =~ DFFR* || ref_name =~ SDFFR* || \
	 ref_name =~ DFFS* || ref_name =~ SDFFS*}]
redirect -tee [file join $REPORT_DIR "00_fifo_mapping_postcompile.rpt"] {
	echo "FIFO_SCHEMA=V23_DECODER_PIXEL_COUNT_CLEAR"
	echo "FIFO_CELL_COUNT=[sizeof_collection $FIFO_CELLS]"
	echo "FIFO_COUNT_NAMED_CELL_COUNT=[sizeof_collection $FIFO_COUNT_CELLS]"
	echo "FIFO_WR_PTR_CELL_COUNT=[sizeof_collection $FIFO_WR_PTR_CELLS]"
	echo "FIFO_RD_PTR_CELL_COUNT=[sizeof_collection $FIFO_RD_PTR_CELLS]"
	echo "ENCODER_ACTIVE_CELL_COUNT=[sizeof_collection $ENCODER_ACTIVE_CELLS]"
	echo "ENCODER_BYTE_INDEX_CELL_COUNT=[sizeof_collection $ENCODER_BYTE_INDEX_CELLS]"
	echo "ENCODER_VALID_CELL_COUNT=[sizeof_collection $ENCODER_VALID_CELLS]"
	echo "DECODER_PIXEL_COUNT_CELL_COUNT=[sizeof_collection $DECODER_PIXEL_COUNT_CELLS]"
	echo "DECODER_PIXEL_COUNT_CLEAR_CELL_COUNT=[sizeof_collection $DECODER_PIXEL_COUNT_CLEAR_CELLS]"
	foreach_in_collection FIFO_PTR_CELL \
		[add_to_collection $FIFO_WR_PTR_CELLS $FIFO_RD_PTR_CELLS] {
		echo "FIFO_PTR_CELL=[get_attribute $FIFO_PTR_CELL full_name] REF=[get_attribute $FIFO_PTR_CELL ref_name]"
	}
	foreach_in_collection ENCODER_STATE_CELL [add_to_collection \
		[add_to_collection $ENCODER_ACTIVE_CELLS $ENCODER_BYTE_INDEX_CELLS] \
		$ENCODER_VALID_CELLS] {
		echo "ENCODER_STATE_CELL=[get_attribute $ENCODER_STATE_CELL full_name] REF=[get_attribute $ENCODER_STATE_CELL ref_name]"
	}
	foreach_in_collection DECODER_COUNT_CELL $DECODER_PIXEL_COUNT_CELLS {
		echo "DECODER_PIXEL_COUNT_CELL=[get_attribute $DECODER_COUNT_CELL full_name] REF=[get_attribute $DECODER_COUNT_CELL ref_name]"
	}
}
if {[sizeof_collection $FIFO_CELLS] == 0} {
	error "Mapped u_tx_fifo hierarchy is missing."
}
if {[sizeof_collection $FIFO_COUNT_CELLS] != 0} {
	error "Obsolete u_tx_fifo count state remains after compile."
}
if {[sizeof_collection $FIFO_WR_PTR_CELLS] != 5 ||
	[sizeof_collection $FIFO_RD_PTR_CELLS] != 5} {
	error "Expected five mapped write-pointer and five mapped read-pointer registers."
}
if {[sizeof_collection $ENCODER_ACTIVE_CELLS] != 1 ||
	[sizeof_collection $ENCODER_BYTE_INDEX_CELLS] != 2 ||
	[sizeof_collection $ENCODER_VALID_CELLS] != 1} {
	error "Expected mapped active, two-bit byte_index, and data_out_valid encoder state."
}
if {[sizeof_collection $DECODER_PIXEL_COUNT_CELLS] != 13} {
	error "Expected thirteen mapped decoder pixel_count registers."
}
if {[sizeof_collection $DECODER_PIXEL_COUNT_CLEAR_CELLS] != 13} {
	error "Every decoder pixel_count register must map to an async reset/set cell (DFFR/DFFS family)."
}

# ------------------------------------------------------------------------------
# 5. Innovus-compatible naming and reports
# ------------------------------------------------------------------------------
print_stage "POST-COMPILE CHECKS AND REPORTS"
define_name_rules T18_NAME_RULE -allowed {A-Z a-z 0-9 _} \
	-max_length 255 -type cell
define_name_rules T18_NAME_RULE -allowed {A-Z a-z 0-9 _[]} \
	-max_length 255 -type net
define_name_rules T18_NAME_RULE -map {{"\\*cell\\*" "cell"}}
define_name_rules T18_NAME_RULE -case_insensitive
change_names -hierarchy -rules T18_NAME_RULE

redirect -tee [file join $REPORT_DIR "01_check_design_postcompile.rpt"] {
	check_design
}
redirect -tee [file join $REPORT_DIR "02_check_timing.rpt"] {
	check_timing
}
redirect -tee [file join $REPORT_DIR "03_clocks.rpt"] {
	report_clock
}
redirect -tee [file join $REPORT_DIR "04_timing_max.rpt"] {
	report_timing -delay_type max -significant_digits 6 -max_paths 10 -nosplit
}
redirect -tee [file join $REPORT_DIR "05_timing_min.rpt"] {
	report_timing -delay_type min -significant_digits 6 -max_paths 10 -nosplit
}
redirect -tee [file join $REPORT_DIR "06_area_hier.rpt"] {
	report_area -hierarchy -nosplit
}
redirect -tee [file join $REPORT_DIR "07_power.rpt"] {
	report_power -analysis_effort low
}
redirect -tee [file join $REPORT_DIR "08_constraints.rpt"] {
	report_constraint -all_violators -nosplit
}
redirect -tee [file join $REPORT_DIR "09_qor.rpt"] {
	report_qor
}
redirect [file join $REPORT_DIR "10_references.rpt"] {
	report_reference -hierarchy
}

set TOTAL_CELL_COUNT [sizeof_collection [get_cells -hierarchical -quiet *]]
set SEQ_CELL_COUNT [sizeof_collection [get_cells -hierarchical -quiet \
	-filter {is_sequential == true}]]
set DESIGN_AREA [get_attribute [current_design] area]

set WORST_MAX_PATH [get_timing_paths -delay_type max -max_paths 1]
set WORST_MIN_PATH [get_timing_paths -delay_type min -max_paths 1]

print_stage "SYNTHESIS SUMMARY"
echo "SUMMARY: TOP                    = $TOP"
echo "SUMMARY: RETIMING_ENABLED       = $ENABLE_RETIMING"
echo "SUMMARY: FORMALITY_SVF          = $SVF_FILE"
echo "SUMMARY: TOTAL_CELL_COUNT       = $TOTAL_CELL_COUNT"
echo "SUMMARY: SEQUENTIAL_CELL_COUNT  = $SEQ_CELL_COUNT"
echo "SUMMARY: MAPPED_AREA            = $DESIGN_AREA"
if {[sizeof_collection $WORST_MAX_PATH] > 0} {
	echo "SUMMARY: WORST_MAX_SLACK_NS     = [get_attribute $WORST_MAX_PATH slack]"
} else {
	echo "SUMMARY: WORST_MAX_SLACK_NS     = NO_TIMING_PATH"
}
if {[sizeof_collection $WORST_MIN_PATH] > 0} {
	echo "SUMMARY: WORST_MIN_SLACK_NS     = [get_attribute $WORST_MIN_PATH slack]"
} else {
	echo "SUMMARY: WORST_MIN_SLACK_NS     = NO_TIMING_PATH"
}
echo "SUMMARY: Inspect 08_constraints.rpt for all timing/design violations."

# ------------------------------------------------------------------------------
# 6. Handoff files
# ------------------------------------------------------------------------------
set RESULT_BASE [file join $RESULT_DIR "${TOP}_syn"]
write -hierarchy -format ddc -output "${RESULT_BASE}.ddc"
write -hierarchy -format verilog -output "${RESULT_BASE}.v"
write_sdf -version 2.1 -context verilog "${RESULT_BASE}.sdf"
write_sdc "${RESULT_BASE}.sdc"
set_svf -off

echo "========================================================================"
echo "T18 synthesis completed: $TOP"
echo "Reports: $REPORT_DIR"
echo "Results: $RESULT_DIR"
echo "========================================================================"

quit
