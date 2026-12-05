#!/usr/bin/env python3
"""Check a partial-reconfiguration build without trusting nextpnr's own map.

    pr_check.py --tilegrid T --pins pins.json --static S.fasm S_routed.json \
                --module A.fasm A_routed.json [--module B.fasm B_routed.json ...]

The region is worked out again here, from the pblock's site ranges and
tilegrid.json alone, with the same programmable-unit rule (UG909 ch. 7):
an INT column is owned when both its neighbours are in the box, a CLE or
interface column with its INT column, a BRAM/DSP/URAM column with its
interface column. Then:

  1. the static FASM sets nothing in an owned tile, except the clock pins'
     HDISTR drivers' row (reported, not failed: see below);
  2. each module FASM sets nothing outside the owned tiles;
  3. the wires both builds use are exactly the partition pins;
  4. the region computed here matches the box in the pins file;
  5. with --frames A.frames B.frames (fasm2bit output for static+A and
     static+B): every word that differs lies in an owned tile's frames and
     words, so loading the region's frames switches A to B and leaves every
     static bit as it was.

Exit status 0 only if every check passes.
"""
import argparse
import json
import re
import sys

SITE = re.compile(r"^(.+)_X(\d+)Y(\d+)$")


def owned_tiles(tg, ranges):
    want = []
    for r in ranges:
        a, _, b = r.partition(":")
        b = b or a
        ma, mb = SITE.match(a), SITE.match(b)
        if not ma or not mb or ma[1] != mb[1]:
            sys.exit(f"cannot read range {r}")
        want.append((ma[1], min(int(ma[2]), int(mb[2])), min(int(ma[3]), int(mb[3])),
                     max(int(ma[2]), int(mb[2])), max(int(ma[3]), int(mb[3]))))
    grid = {}
    bx0 = by0 = 10 ** 9
    bx1 = by1 = -1
    for name, t in tg.items():
        x, y = t["grid_x"], t["grid_y"]
        grid[(x, y)] = (name, t["type"])
        for site in (t.get("sites") or {}):
            m = SITE.match(site)
            if not m:
                continue
            for typ, x0, y0, x1, y1 in want:
                if m[1] == typ and x0 <= int(m[2]) <= x1 and y0 <= int(m[3]) <= y1:
                    tall = 4 if t["type"].startswith(("BRAM", "DSP")) else 14 if t["type"].startswith("URAM") else 0
                    bx0, bx1 = min(bx0, x), max(bx1, x)
                    by0, by1 = min(by0, y - tall), max(by1, y)
    if bx1 < 0:
        sys.exit("the ranges name no site in this tilegrid")

    def col(x):
        for y in range(by0, by1 + 1):
            n = grid.get((x, y), ("", "NULL"))[1]
            if not n.startswith(("NULL", "RCLK")):
                return n
        return "NULL"

    inb = lambda x: bx0 <= x <= bx1
    is_int = lambda x: inb(x) and col(x) == "INT"
    is_intf = lambda x: inb(x) and col(x).startswith("INT_INTF")
    is_cle = lambda x: inb(x) and col(x).startswith("CLE")
    is_hard = lambda x: inb(x) and col(x).startswith(("BRAM", "DSP", "URAM"))
    own = {}
    for x in range(bx0, bx1 + 1):
        own[x] = is_int(x) and (is_cle(x - 1) or is_intf(x - 1)) and (is_cle(x + 1) or is_intf(x + 1))
    for x in range(bx0, bx1 + 1):
        if is_cle(x) or is_intf(x):
            own[x] = (is_int(x - 1) and own[x - 1]) or (is_int(x + 1) and own[x + 1])
    for x in range(bx0, bx1 + 1):
        if is_hard(x):
            own[x] = (is_intf(x - 1) and own[x - 1]) or (is_intf(x + 1) and own[x + 1])
    cols = [x for x in range(bx0, bx1 + 1) if own[x]]
    tiles = {grid[(x, y)][0] for x in cols for y in range(by0, by1 + 1) if (x, y) in grid}
    return tiles, [min(cols), by0, max(cols), by1]


def fasm_tiles(path):
    out = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            tile = line.split(".", 1)[0]
            out.setdefault(tile, []).append(line)
    return out


def routed_wires(path):
    j = json.load(open(path))
    top = next(m for m in j["modules"].values() if m.get("attributes", {}).get("top"))
    wires = set()
    for net in top["netnames"].values():
        r = net.get("attributes", {}).get("ROUTING", "")
        parts = r.split(";")
        for i in range(0, len(parts) - 2, 3):
            if parts[i]:
                wires.add(parts[i])
    return wires


def read_frames(path):
    out = {}
    with open(path) as f:
        for line in f:
            p = line.split()
            if len(p) == 2:
                out[int(p[0], 16)] = [int(w, 16) for w in p[1].split(",")]
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tilegrid", required=True)
    ap.add_argument("--pins", required=True)
    ap.add_argument("--static", nargs=2, metavar=("FASM", "ROUTED_JSON"), required=True)
    ap.add_argument("--module", nargs=2, metavar=("FASM", "ROUTED_JSON"), action="append", default=[])
    ap.add_argument("--frames", nargs=2, metavar=("A_FRAMES", "B_FRAMES"))
    a = ap.parse_args()

    tg = json.load(open(a.tilegrid))
    pins = json.load(open(a.pins))
    owned, box = owned_tiles(tg, pins["ranges"])
    fails = 0

    def check(ok, msg):
        nonlocal fails
        print(("PASS " if ok else "FAIL ") + msg)
        fails += 0 if ok else 1

    check(box == pins["box"], f"region here {box} == pins file {pins['box']} ({len(owned)} owned tiles)")
    pin_wires = {p["wire"] for p in pins["pins"]}

    st = fasm_tiles(a.static[0])
    # Static's clock partition pins are HDISTR nodes that run along the
    # region's RCLK row; their WIRE.*.USED bits there are static's and reach the
    # partial unchanged (the frames check below proves it).
    spine = lambda f: re.search(r"\.WIRE\.CLK_HDISTR[A-Z_0-9]*\.USED\.", f)
    inside = {t: [x for x in f if not spine(x)] for t, f in st.items() if t in owned}
    nspine = sum(len(f) for t, f in st.items() if t in owned) - sum(map(len, inside.values()))
    inside = {t: f for t, f in inside.items() if f}
    if nspine:
        print(f"note static sets {nspine} HDISTR USED bit(s) of its clock pins inside the region")
    check(not inside, f"static FASM sets nothing in the region ({sum(map(len, st.values()))} lines)")
    for t, f in sorted(inside.items())[:10]:
        print(f"       {t}: {f[0]}" + (f" (+{len(f) - 1})" if len(f) > 1 else ""))
    sw = routed_wires(a.static[1])

    for fasm, routed in a.module:
        mt = fasm_tiles(fasm)
        outside = {t: f for t, f in mt.items() if t not in owned}
        check(not outside, f"{fasm}: sets nothing outside the region ({sum(map(len, mt.values()))} lines)")
        for t, f in sorted(outside.items())[:10]:
            print(f"       {t}: {f[0]}" + (f" (+{len(f) - 1})" if len(f) > 1 else ""))
        mw = routed_wires(routed)
        shared = sw & mw
        # The VCC/GND nodes are tied to every tile; both builds start from them.
        shared = {w for w in shared if not re.search(r"/(VCC|GND)_WIRE", w)}
        extra, missing = shared - pin_wires, (pin_wires & mw) - shared
        check(not extra, f"{routed}: shares only partition pins with static ({len(shared)} shared)")
        for w in sorted(extra)[:10]:
            print(f"       also shared: {w}")
        if missing:
            print(f"       note: {len(missing)} pin wire(s) the module uses but static does not: {sorted(missing)[:4]}")
    if a.frames:
        # (frame address, word) -> owned?
        # Per frame column, the words from the region's lowest owned tile to
        # its highest. Not tile by tile: tilegrid leaves words between tiles
        # unassigned (e.g. 90-92 of a column, between INT_X19Y89 at 87-89 and
        # RCLK_INT_L_X19Y89 at 93-95), and pips below the RCLK row set bits
        # there.
        cols = {}
        for t in owned:
            b = (tg[t].get("bits") or {}).get("CLB_IO_CLK")
            if b:
                key = (int(b["baseaddr"], 16), b["frames"])
                lo, hi = cols.get(key, (10 ** 9, -1))
                cols[key] = (min(lo, b["offset"]), max(hi, b["offset"] + b["words"]))
        spans = [(base, base + n, lo, hi) for (base, n), (lo, hi) in cols.items()]
        fa, fb = read_frames(a.frames[0]), read_frames(a.frames[1])
        bad, ndiff, fars = [], 0, set()
        for far in sorted(set(fa) | set(fb)):
            wa, wb = fa.get(far, []), fb.get(far, [])
            for w in range(max(len(wa), len(wb))):
                if (wa[w] if w < len(wa) else 0) == (wb[w] if w < len(wb) else 0):
                    continue
                ndiff += 1
                fars.add(far)
                if not any(f0 <= far < f1 and w0 <= w < w1 for f0, f1, w0, w1 in spans):
                    bad.append((far, w))
        check(ndiff > 0, f"A and B differ ({ndiff} words in {len(fars)} frames)")
        check(not bad, f"every differing word is in the region ({len(bad)} outside)")
        for far, w in bad[:10]:
            print(f"       frame 0x{far:08X} word {w}")
    print("all checks passed" if not fails else f"{fails} check(s) failed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
