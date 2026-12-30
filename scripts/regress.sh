#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ -f "$HOME/oss-cad-suite/environment" ]; then
    # shellcheck disable=SC1091
    source "$HOME/oss-cad-suite/environment"
fi

if [ ! -f verification/test_vectors/A.hex ]; then
    if [ -f verification/golden_vectors/A.hex ]; then
        mkdir -p verification/test_vectors
        cp verification/golden_vectors/*.hex verification/test_vectors/
    else
        echo "ERROR: No test vectors found in verification/test_vectors or verification/golden_vectors" >&2
        exit 1
    fi
fi

RTL_SRCS=(
    rtl/pe/systolic_pe.sv
    rtl/array/systolic_array.sv
    rtl/memory/ping_pong_buffer.sv
    rtl/memory/buffer_controller.sv
    rtl/control/array_feeder.sv
    rtl/control/accelerator_controller.sv
    rtl/axi/axi_stream_input.sv
    rtl/axi/output_requant.sv
    rtl/axi/axi_stream_output.sv
    rtl/top/systolic_accelerator_top.sv
)

echo "=== [1/2] Icarus Verilog Regression ==="
rm -f verification/test_vectors/C_rtl.hex
iverilog -g2012 -o regress_sim.vvp "${RTL_SRCS[@]}" tb/accelerator_tb.sv
vvp regress_sim.vvp
python3 python/compare_results.py

echo "=== [2/2] Verilator Regression (--assert --coverage) ==="
rm -f verification/test_vectors/C_rtl.hex
verilator --binary --timing --assert --coverage -Mdir obj_dir_regress --top-module accelerator_tb \
    -Wno-DECLFILENAME -Wno-TIMESCALEMOD -Wno-PINCONNECTEMPTY -Wno-MULTITOP \
    -Wno-GENUNNAMED -Wno-WIDTHEXPAND -Wno-UNUSEDSIGNAL -Wno-CASEINCOMPLETE \
    -Wno-INITIALDLY -Wno-SYNCASYNCNET -Wno-IMPLICITSTATIC \
    "${RTL_SRCS[@]}" tb/accelerator_tb.sv
./obj_dir_regress/Vaccelerator_tb
python3 python/compare_results.py

rm -rf regress_sim.vvp obj_dir_regress coverage.dat
echo "=== REGRESSION PASSED ==="
