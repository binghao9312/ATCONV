set_app_var sh_continue_on_error false

foreach required_env {DDC_PATH OUT_DIR} {
	if {![info exists env($required_env)] || $env($required_env) eq ""} {
		error "Missing required environment variable: $required_env"
	}
}

set DDC_PATH [file normalize $env(DDC_PATH)]
set OUT_DIR  [file normalize $env(OUT_DIR)]
file mkdir $OUT_DIR

read_ddc $DDC_PATH
current_design serial_atconv_top
link

set SERIAL_OUTPUT_PORTS [get_ports {data_out[*] data_out_valid}]
set IRQ_OUTPUT_PORT     [get_ports irq]
set ALL_OUTPUT_PORTS    [add_to_collection $SERIAL_OUTPUT_PORTS $IRQ_OUTPUT_PORT]

remove_output_delay $ALL_OUTPUT_PORTS
set_output_delay -max 2.0 -clock CLK -clock_fall $SERIAL_OUTPUT_PORTS
set_output_delay -min 0.0 -clock CLK -clock_fall $SERIAL_OUTPUT_PORTS
set_output_delay -max 2.0 -clock CLK $IRQ_OUTPUT_PORT
set_output_delay -min 0.0 -clock CLK $IRQ_OUTPUT_PORT

redirect [file join $OUT_DIR "00_units.rpt"] {
	report_units
}
redirect [file join $OUT_DIR "01_audit_manifest.rpt"] {
	echo "DESIGN=serial_atconv_top"
	echo "SOURCE_DDC=mapped 4ROW generic baseline"
	echo "LIBRARY=lsi_10k.db"
	echo "CLOCK_PERIOD_NS=15.0"
	echo "CLOCK_UNCERTAINTY_NS=0.2"
	echo "SERIAL_OUTPUT_CAPTURE_EDGE=falling"
	echo "SERIAL_OUTPUT_AVAILABLE_HALF_CYCLE_NS=7.5"
	echo "OUTPUT_DELAY_MAX_NS=2.0"
	echo "OUTPUT_DELAY_MIN_NS=0.0"
	echo "GENERIC_LIBRARY_CAPACITANCE_UNIT_FF=0.1"
	echo "GENERIC_40PF_LOAD_VALUE=400000"
	echo "SIGNOFF_STATUS=NOT_T18_NOT_PAD_NOT_POSTROUTE"
}

set_load 0.1 $ALL_OUTPUT_PORTS
redirect [file join $OUT_DIR "02_output_halfcycle_generic_max.rpt"] {
	report_timing -delay_type max -to $SERIAL_OUTPUT_PORTS \
		-max_paths 20 -significant_digits 6 -nosplit
}
redirect [file join $OUT_DIR "03_output_halfcycle_generic_min.rpt"] {
	report_timing -delay_type min -to $SERIAL_OUTPUT_PORTS \
		-max_paths 20 -significant_digits 6 -nosplit
}

# lsi_10k uses 0.1 ff per capacitance unit: 40 pF is 400000 units.
# This is a generic core-only stress test, not a T18 pad sign-off analysis.
set_load 400000 $ALL_OUTPUT_PORTS
redirect [file join $OUT_DIR "04_output_40pf_generic_stress_max.rpt"] {
	report_timing -delay_type max -to $SERIAL_OUTPUT_PORTS \
		-max_paths 20 -significant_digits 6 -nosplit
}
redirect [file join $OUT_DIR "05_output_40pf_generic_stress_min.rpt"] {
	report_timing -delay_type min -to $SERIAL_OUTPUT_PORTS \
		-max_paths 20 -significant_digits 6 -nosplit
}
redirect [file join $OUT_DIR "06_constraints_40pf_generic_stress.rpt"] {
	report_constraint -all_violators -nosplit
}
redirect [file join $OUT_DIR "07_check_timing.rpt"] {
	check_timing
}

quit
