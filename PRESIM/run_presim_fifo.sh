#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
project_root=$(cd "${script_dir}/.." && pwd)
cd "${project_root}"

for required_file in \
	RTL/sync_serial_fifo.v \
	PRESIM/testfixture_fifo.v; do
	if [[ ! -f "${required_file}" ]]; then
		echo "Missing FIFO PRESIM input: ${required_file}" >&2
		exit 1
	fi
done

if ! command -v vcs >/dev/null 2>&1; then
	echo "VCS is not available; load the VCS module before running PRESIM." >&2
	exit 1
fi

rm -rf -- PRESIM/build/fifo
mkdir -p PRESIM/build/fifo

vcs -full64 -sverilog \
	-timescale=1ns/10ps \
	RTL/sync_serial_fifo.v \
	PRESIM/testfixture_fifo.v \
	-top testfixture_fifo \
	-Mdir=PRESIM/build/fifo/csrc \
	-o PRESIM/build/fifo/simv \
	-l PRESIM/build/fifo/compile.log

./PRESIM/build/fifo/simv -l PRESIM/build/fifo/sim.log

if ! grep -q "SYNC SERIAL FIFO WRAP-POINTER: PASS" \
	PRESIM/build/fifo/sim.log; then
	echo "FIFO PRESIM regression failed." >&2
	exit 1
fi
