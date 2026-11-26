#!/bin/bash
# Reads kv260_uram_edge_sweep's flags over the PS debug port (no Linux needed).
#   ./test.sh [PL0_REF_CTRL value]   default 0x01022800 = 12.5 MHz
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
  echo 'for {set k 2} {$k < 8} {incr k} { append s [format " %08x" [r [expr {4 * $k}]]] }'
  echo 'puts "SWEEP $s"'
} | "$ROOT/env/kv260_xsdb.sh" | tr -cd '\11\12\15\40-\176' | grep SWEEP > "$HERE/test.out"
python3 - "$HERE" <<'PY'
import sys
from collections import defaultdict
here = sys.argv[1]
w = open(f'{here}/test.out').read().split()
assert w[1] == 'id' and w[2] == '5d9b0004', 'wrong design or no read'
v = [int(x, 16) for x in w[5:11]]
bits = lambda o: [(v[o + i // 32] >> (i % 32)) & 1 for i in range(64)]
ok, plus, other = bits(0), bits(2), bits(4)
tab = defaultdict(lambda: [0, 0, 0, 0])
for i, l in enumerate(open(f'{here}/sites.txt')):
    cr = l.split()[3]
    tab[cr][3 if other[i] or (ok[i] and plus[i]) else 1 if plus[i] else 0 if ok[i] else 2] += 1
print(f'{w[4]} cycles checked')
print('region  right  +1(other edge)  none  mixed/other')
for cr, (a, b, c, d) in sorted(tab.items()):
    print(f'{cr:7} {a:5} {b:8} {c:12} {d:6}')
print('URAM-EDGE-SWEEP', 'PASS' if sum(plus) + sum(other) == 0 and all(ok) else 'FAIL')
PY
