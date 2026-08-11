#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
project_root=$(cd "${script_dir}/.." && pwd)
cd "${project_root}"

echo "========================================================================"
echo "PRESIM 1/3: FIFO wrap-pointer boundary regression"
echo "========================================================================"
bash PRESIM/run_presim_fifo.sh

echo "========================================================================"
echo "PRESIM 2/3: core RTL"
echo "========================================================================"
bash PRESIM/run_presim_core.sh

echo "========================================================================"
echo "PRESIM 3/3: CHIP wrapper with functional pad stubs"
echo "========================================================================"
bash PRESIM/run_presim_pad_stub.sh

echo "========================================================================"
echo "PRESIM ALL: FIFO, core, and pad-stub regressions PASS"
echo "========================================================================"
