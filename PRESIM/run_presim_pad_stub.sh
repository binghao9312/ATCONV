#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
project_root=$(cd "${script_dir}/.." && pwd)
cd "${project_root}"

for required_file in \
	PRESIM/tpz973gv_sim_stub.v \
	RTL/sync_serial_fifo.v \
	RTL/serial_command_decoder.v \
	RTL/serial_result_encoder.v \
	RTL/atconv_stream_core.v \
	RTL/serial_atconv_top.v \
	RTL/CHIP.v \
	PRESIM/testfixture_serial.v \
	PRESIM/vcs_pad_stub.f \
	data/img.dat \
	data/layer0_golden.dat \
	data/layer1_golden.dat; do
	if [[ ! -f "${required_file}" ]]; then
		echo "Missing PRESIM pad-stub input: ${required_file}" >&2
		exit 1
	fi
done

if ! command -v vcs >/dev/null 2>&1; then
	echo "VCS is not available; load the VCS module before running PRESIM." >&2
	exit 1
fi

# Always rebuild this generated directory so stale VCS objects cannot mask
# source, file-list, or option changes.
rm -rf -- PRESIM/build/pad_stub
mkdir -p PRESIM/build/pad_stub

# Functional wrapper check only. Do not combine this stub with tpz973gv.v.
vcs -full64 -sverilog \
	+define+T18_PAD_SIM \
	-timescale=1ns/10ps \
	-f PRESIM/vcs_pad_stub.f \
	-top testfixture_serial \
	-Mdir=PRESIM/build/pad_stub/csrc \
	-o PRESIM/build/pad_stub/simv \
	-l PRESIM/build/pad_stub/compile.log

./PRESIM/build/pad_stub/simv -l PRESIM/build/pad_stub/sim.log

if ! grep -q "8-BIT FIXED-CYCLE VALID-ONLY ATCONV: PASS" \
	PRESIM/build/pad_stub/sim.log; then
	echo "PRESIM pad-stub regression failed." >&2
	exit 1
fi
