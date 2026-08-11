#!/usr/bin/env bash
set -uo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
project_root=$(cd "${script_dir}/.." && pwd)
cd "${project_root}"

if [[ ! -f "SYN/dc.tcl" || ! -f "RTL/serial_atconv_top.v" ]]; then
	echo "Incomplete RTL/SYN phase tree." >&2
	exit 1
fi

mkdir -p SYN/report SYN/result
console_log="SYN/dc_console.log"

if [[ -z "${T18_DB_DIR:-}" ]]; then
	echo "T18_DB_DIR must point to the authorized standard-cell DB directory." >&2
	exit 1
fi
if [[ "${SYNTH_WITH_PADS:-1}" != "0" && -z "${T18_PAD_DB:-}" ]]; then
	echo "T18_PAD_DB must point to the authorized I/O timing DB when pads are enabled." >&2
	exit 1
fi

echo "========================================================================"
echo "Launching Design Compiler"
echo "Console log: ${console_log}"
echo "SYNTH_WITH_PADS=${SYNTH_WITH_PADS:-1}"
echo "ENABLE_RETIMING=${ENABLE_RETIMING:-1}"
echo "ENABLE_HOLD_FIX=${ENABLE_HOLD_FIX:-1}"
echo "T18_DB_DIR=${T18_DB_DIR}"
echo "T18_PAD_DB=${T18_PAD_DB:-not-used-in-core-only-mode}"
echo "========================================================================"

set +e
dc_shell -f SYN/dc.tcl 2>&1 | tee "${console_log}"
dc_status=${PIPESTATUS[0]}
set -e

error_count=$(grep -c -E '^[[:space:]]*Error:' "${console_log}" 2>/dev/null || true)
warning_count=$(grep -c -E '^[[:space:]]*Warning:' "${console_log}" 2>/dev/null || true)

echo "========================================================================"
echo "Design Compiler exit status: ${dc_status}"
echo "Console Error lines       : ${error_count}"
echo "Console Warning lines     : ${warning_count}"
echo "Full console log          : ${console_log}"
echo "========================================================================"

if [[ ${dc_status} -ne 0 || ${error_count} -ne 0 ]]; then
	echo "SYN failed: inspect the first Error line and its preceding context." >&2
	exit 1
fi

echo "SYN command completed; confirm timing and constraint reports have no violations."
