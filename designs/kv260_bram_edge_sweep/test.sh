#!/bin/bash
# Reads kv260_bram_edge_sweep's flags over the PS debug port (no Linux needed).
#   ./test.sh [PL0_REF_CTRL value]   default 0x01022800 = 12.5 MHz
# Slow on purpose: a RAM on the wrong edge reads address + 1 at any speed, and
# at 80 ns a cycle no site fails setup.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
CLK="${1:-0x01022800}"
{
  echo "mwr -force 0xFF5E00C0 $CLK"
  echo 'after 200'
  echo 'proc r {o} { return [mrd -force -value [expr {0xA0001000 + $o}]] }'
  echo 'mwr -force 0xA0001000 1'
  echo 'after 1000'
  echo 'set s [format "id %08x cycles %u" [r 0] [r 4]]'
  echo 'for {set k 2} {$k < 29} {incr k} { append s [format " %08x" [r [expr {4 * $k}]]] }'
  echo 'puts "SWEEP $s"'
} | "$ROOT/env/kv260_xsdb.sh" | tr -cd '\11\12\15\40-\176' | grep SWEEP > "$HERE/test.out"
python3 - "$HERE" <<'PY'
import sys
here = sys.argv[1]
w = open(f'{here}/test.out').read().split()
assert w[1] == 'id' and w[2] == '5d9b0003', 'wrong design or no read'
cyc = int(w[4]); v = [int(x, 16) for x in w[5:32]]
bits = lambda off: [(v[off + i // 32] >> (i % 32)) & 1 for i in range(288)]
ok, plus, other = bits(0), bits(9), bits(18)
sites = [l.split() for l in open(f'{here}/sites.txt')]
from collections import defaultdict
tab = defaultdict(lambda: [0, 0, 0, 0])
for i, (_, s, t, cr) in enumerate(sites):
    col = t.split('Y')[0]
    key = (col, cr)
    if other[i] or (ok[i] and plus[i]): tab[key][3] += 1
    elif plus[i]: tab[key][1] += 1
    elif ok[i]: tab[key][0] += 1
    else: tab[key][2] += 1
print(f'{cyc} cycles checked')
print('column    region  right  +1(other edge)  none  mixed/other')
for (col, cr), (a, b, c, d) in sorted(tab.items()):
    print(f'{col:9} {cr:7} {a:5} {b:8} {c:12} {d:6}')
bad = sum(plus) + sum(other)
print('BRAM-EDGE-SWEEP', 'PASS' if bad == 0 and all(ok) else 'FAIL')
PY
