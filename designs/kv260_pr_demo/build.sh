#!/bin/bash
# Partial-reconfiguration demo for the XCK26: one static build, two modules
# (rm_a, rm_b) for the same region, then tools/pr_check.py on the result.
# Place and route only -- no partial bitstream is written yet.
set -e
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
NP="$ROOT/nextpnr-xilinx/build/nextpnr-xilinx"
DB="$ROOT/nextpnr-xilinx/xilinx/xck26.bin"
TG="$ROOT/prjuray/database/zynqusp/xck26-sfvc784-2LV-c/tilegrid.json"
cd "$HERE"

# Static: the module is a black box. rm_c fills most of the region, so the
# clock pin is shown reaching every column, not one slice.
# -noclkbuf on the modules, because their
# clock arrives on a partition pin already buffered by static's BUFG.
yosys -q -p "read_verilog top.v rp_stub.v
             synth_xilinx -family xcup -flatten -nocarry -top top
             write_json static.json"
for m in a b c; do
    yosys -q -p "read_verilog rm_$m.v
                 synth_xilinx -family xcup -flatten -nocarry -noclkbuf -noiopad -top rp
                 write_json rm_$m.json"
done

"$NP" --chipdb "$DB" --json static.json --xdc top.xdc --pr-static --pr-pins pins.json \
      --write static_routed.json --fasm static.fasm > static.log 2>&1 || { tail -20 static.log; exit 1; }
for m in a b c; do
    "$NP" --chipdb "$DB" --json rm_$m.json --pr-module pins.json \
          --write rm_${m}_routed.json --fasm rm_$m.fasm > rm_$m.log 2>&1 || { tail -20 rm_$m.log; exit 1; }
done

# Static + each module, assembled into frames by prjuray (as make_bitstream.sh
# does). The two frame sets must differ only inside the region.
URAY_VIVADO="${URAY_VIVADO:-true}" source "$ROOT/env/uray_env.sh" zynq_usp_5ev > /dev/null || exit 1
. "$ROOT/prjuray/env/bin/activate"
export PYTHONPATH="$ROOT/prjuray:${PYTHONPATH:-}"
for m in a b; do
    cat static.fasm rm_$m.fasm > full_$m.fasm
    python3 "$ROOT/tools/check_fasm_vs_uraydb.py" full_$m.fasm --filter full_$m.filtered.fasm > full_$m.check.log || true
    python3 "$ROOT/prjuray/utils/fasm2bit.py" --db-root "$URAY_FAMILY_DIR" --part "$URAY_PART" \
        --architecture "$URAY_ARCH" --xcframes2bit "$URAY_TOOLS_DIR/xcframes2bit" \
        --frames-file full_$m.frames full_$m.filtered.fasm full_$m.bit > full_$m.bit.log 2>&1 \
        || { tail -5 full_$m.bit.log; exit 1; }
done

python3 "$ROOT/tools/pr_check.py" --tilegrid "$TG" --pins pins.json \
    --static static.fasm static_routed.json \
    --module rm_a.fasm rm_a_routed.json --module rm_b.fasm rm_b_routed.json \
    --module rm_c.fasm rm_c_routed.json \
    --frames full_a.frames full_b.frames
