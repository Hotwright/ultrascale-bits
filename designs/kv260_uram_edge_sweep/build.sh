#!/bin/bash
# KV260 board test: clock edge of every URAM288 site (top.v).
#   ./build.sh && ../make_bitstream.sh . && ../../env/kv260_jtag_load.sh top.bit && ./test.sh
set -e
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
NEXTPNR="${NEXTPNR:-$ROOT/../eda-tools/nextpnr/build-xilinx/nextpnr-himbaechel}"
BLOCK="${BLOCK:-$ROOT/../hotc/blocks/processors/zynq-ps8}"
cd "$HERE"
yowasp-yosys -q -l yosys.log -p "read_verilog top.v $BLOCK/ps8_axil.v
             synth_xilinx -family xcup -flatten -nosrl -nodsp -uram -top top
             write_json top.json"
# yosys drops LOC on a memory, so pin RAM g[i] to line i of sites.txt here
python3 - <<'PY'
import json, re
sites = [l.split()[1] for l in open('sites.txt')]
j = json.load(open('top.json'))
n = 0
for name, c in j['modules']['top']['cells'].items():
    if c['type'] != 'URAM288': continue
    m = re.match(r'g\[(\d+)\]\.m', name)
    if not m: raise SystemExit(f'unexpected URAM288 cell {name}')
    c['attributes']['LOC'] = sites[int(m[1])]; n += 1
assert n == len(sites), (n, len(sites))
json.dump(j, open('top.json', 'w'))
print(f'{n} URAM288 cells pinned')
PY
"$NEXTPNR" --device xck26-sfvc784-2LV-c --json top.json -o xdc=kv260_ps.xdc -o fasm=top.fasm --write top.routed.json 2>&1 | tee nextpnr.log | grep -E "Max frequency|ERROR" | tail -2
python3 "$ROOT/tools/check_fasm_vs_uraydb.py" top.fasm --filter top.filtered.fasm | grep -v "^   " | tail -3
