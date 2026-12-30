#!/usr/bin/env bash
set -euo pipefail

# Magic GDS stream-out, Magic DRC, SPICE extraction, and Netgen LVS.
# Usage:
#   bash synth/gds_lvs.sh                        # full flow (GDS + DRC + extract + LVS)
#   SKIP_DRC=1 SKIP_EXT=1 bash synth/gds_lvs.sh  # benchmark GDS stream-out only

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

export DESIGN_NAME="${DESIGN_NAME:-systolic_accelerator_top}"
export DEF_FILE="${DEF_FILE:-openroad/route.def}"
if [ -z "${VERILOG_IN:-}" ]; then
    if [ -f openroad/route_pwr.v ]; then
        export VERILOG_IN="openroad/route_pwr.v"
    else
        export VERILOG_IN="openroad/route.v"
    fi
else
    export VERILOG_IN
fi
export GDS_OUT="${GDS_OUT:-openroad/route.gds}"
export SPICE_OUT="${SPICE_OUT:-openroad/route.spice}"
export SPICE_IN="$SPICE_OUT"
export EXT_DIR="${EXT_DIR:-openroad/magic_ext}"
export DRC_RPT="${DRC_RPT:-reports/magic_drc.rpt}"
export LVS_RPT="${LVS_RPT:-reports/netgen_lvs.rpt}"
export SKIP_DRC="${SKIP_DRC:-0}"
export SKIP_EXT="${SKIP_EXT:-0}"
# Tells sky130A_setup.tcl that layout SPICE was extracted from GDS, so fill/tap
# classes are ignored consistently while decap and functional cells are checked.
export MAGIC_EXT_USE_GDS="${MAGIC_EXT_USE_GDS:-1}"

resolve_sky130_pdk() {
    if [ -n "${PDK_ROOT:-}" ]; then
        if [ -d "$PDK_ROOT/sky130A" ]; then echo "$PDK_ROOT/sky130A"; return; fi
        if [ -d "$PDK_ROOT" ]; then echo "$PDK_ROOT"; return; fi
    fi
    local cand
    cand="$(ls -d "$HOME"/.volare/volare/sky130/versions/*/sky130A 2>/dev/null | sort | tail -n 1 || true)"
    if [ -n "$cand" ]; then echo "$cand"; return; fi
    cand="$(ls -d "$HOME"/.ciel/ciel/sky130/versions/*/sky130A 2>/dev/null | sort | tail -n 1 || true)"
    if [ -n "$cand" ]; then echo "$cand"; return; fi
    if [ -d "/usr/share/pdk/sky130A" ]; then echo "/usr/share/pdk/sky130A"; return; fi
}

PDK_DIR="$(resolve_sky130_pdk)"
export PDK_DIR
if [ -z "$PDK_DIR" ]; then
    echo "ERROR: SKY130A PDK not found. Set PDK_ROOT or install sky130A via volare." >&2
    exit 1
fi
# sky130A.magicrc reads $env(PDK_ROOT) and falls back to Volare's build path if unset.
export PDK_ROOT="$(dirname "$PDK_DIR")"

for tool in magic netgen; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: Required tool '$tool' not found in PATH." >&2
        exit 1
    fi
done

for f in "$DEF_FILE" "$VERILOG_IN" \
         "$PDK_DIR/libs.tech/magic/sky130A.magicrc" \
         "$PDK_DIR/libs.tech/netgen/sky130A_setup.tcl" \
         "$PDK_DIR/libs.ref/sky130_fd_sc_hd/spice/sky130_fd_sc_hd.spice"; do
    if [ ! -f "$f" ]; then
        echo "ERROR: Missing required file: $f" >&2
        exit 1
    fi
done

mkdir -p "$(dirname "$GDS_OUT")" "$(dirname "$DRC_RPT")" "$EXT_DIR"

echo "=== Versions ==="
echo "PDK_DIR:     $PDK_DIR"
echo "VERILOG_IN:  $VERILOG_IN"
echo "magic:       $(magic --version)"
echo "netgen:      $(echo 'quit' | netgen -batch 2>&1 | head -n 1)"

echo "=== Step 1: Magic GDS stream-out / DRC / SPICE extraction ==="
MAGIC_START="$(date +%s)"
magic -noconsole -dnull \
    -rcfile "$PDK_DIR/libs.tech/magic/sky130A.magicrc" \
    synth/magic_gds_drc_ext.tcl
MAGIC_END="$(date +%s)"
echo "Magic elapsed: $((MAGIC_END - MAGIC_START)) s"

if [ -f "$GDS_OUT" ]; then
    echo "GDS size: $(ls -lh "$GDS_OUT" | awk '{print $5}') ($GDS_OUT)"
fi

if [ "$SKIP_DRC" != "1" ] && [ -f "$DRC_RPT" ]; then
    echo "=== Magic DRC summary ==="
    tail -n 5 "$DRC_RPT"
fi

if [ "$SKIP_EXT" != "1" ]; then
    if [ ! -f "$SPICE_OUT" ]; then
        echo "ERROR: Magic did not produce $SPICE_OUT; aborting Netgen LVS." >&2
        exit 1
    fi
    echo "=== Step 2: Netgen LVS ==="
    LVS_START="$(date +%s)"
    netgen -batch source synth/netgen_lvs.tcl
    LVS_END="$(date +%s)"
    echo "Netgen elapsed: $((LVS_END - LVS_START)) s"
    if [ -f "$LVS_RPT" ]; then
        echo "=== Netgen LVS summary ==="
        tail -n 25 "$LVS_RPT"
    fi
fi
