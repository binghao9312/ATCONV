#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
project_root=$(cd "${script_dir}/.." && pwd)
cd "${project_root}"

for required_file in \
	RTL/sync_serial_fifo.v \
	RTL/serial_command_decoder.v \
	RTL/serial_result_encoder.v \
	RTL/atconv_stream_core.v \
	RTL/serial_atconv_top.v \
	PRESIM/testfixture_serial.v \
	PRESIM/vcs_core.f \
	data/img.dat \
	data/layer0_golden.dat \
	data/layer1_golden.dat; do
	if [[ ! -f "${required_file}" ]]; then
		echo "Missing PRESIM core input: ${required_file}" >&2
		exit 1
	fi
done

if ! command -v vcs >/dev/null 2>&1; then
	echo "VCS is not available; load the VCS module before running PRESIM." >&2
	exit 1
fi

# Always rebuild this generated directory so stale VCS objects cannot mask
# source, file-list, or option changes.
rm -rf -- PRESIM/build/core
mkdir -p PRESIM/build/core

vcs -full64 -sverilog \
	-timescale=1ns/10ps \
	-f PRESIM/vcs_core.f \
	-top testfixture_serial \
	-Mdir=PRESIM/build/core/csrc \
	-o PRESIM/build/core/simv \
	-l PRESIM/build/core/compile.log

./PRESIM/build/core/simv -l PRESIM/build/core/sim.log

if ! grep -q "8-BIT FIXED-CYCLE VALID-ONLY ATCONV: PASS" \
	PRESIM/build/core/sim.log; then
	echo "PRESIM core regression failed." >&2
	exit 1
fi
