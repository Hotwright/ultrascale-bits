# kv260_pr_demo

Partial reconfiguration with nextpnr-xilinx, no Vivado. One static design and two
reconfigurable modules for the same region of the XCK26. `./build.sh` places and
routes all three, then `tools/pr_check.py` checks them. **No partial bitstream is
written yet**; nothing here has been loaded on a board.

| File | What it is |
|---|---|
| `top.v`, `rp_stub.v` | Static design. `u_rp` is a black box (`rp_stub.v`). |
| `rm_a.v`, `rm_b.v` | Two small modules for `u_rp` (4 FFs each), each synthesised as its own top. |
| `rm_c.v` | A module that fills most of the region (2400 LUTs + FFs), to show the clock pin reaches every column. |
| `top.xdc` | Pins (from `kv260_pmod_blink`) plus the pblock, as UG909 writes it. |

## How it works

`nextpnr-xilinx --pr-static` (code in `nextpnr-xilinx/xilinx/pr.cc`, kept as
`patches/nextpnr-xilinx-pr.patch`):

1. Reads `create_pblock`, `resize_pblock`, `add_cells_to_pblock` and
   `HD.RECONFIGURABLE` from the XDC.
2. Turns the pblock's site ranges into owned tiles. As UG909's `SNAPPING_MODE`
   does for UltraScale+, it keeps whole programmable units only (an INT column with
   both of its neighbours) and logs the columns it drops.
3. Replaces the black box with a RegionPlug, a cell with no bel whose pins are
   fixed wires: the **partition pins**. A data pin is a general-routing node that
   crosses the region's edge. A clock pin is an HDISTR track of the region's clock
   region, so the clock reaches the module through the leaf buffers in its RCLK row.
4. Keeps every static cell and pip out of the owned tiles, then writes
   `pins.json` with the pins, the region and every static wire that reaches into it.

`nextpnr-xilinx --pr-module pins.json` builds a module alone. Its top-level ports
become the same plug pins. Every cell and pip stays inside the owned tiles. The
static wires are blocked, so no node gets a second driver.

The two builds never see each other's netlist; `pins.json` is the whole contract.

## Checks

`tools/pr_check.py` recomputes the region from `tilegrid.json`, not from nextpnr,
and fails if:

- the static FASM sets anything in an owned tile;
- a module FASM sets anything outside one;
- a module and static share any wire other than a partition pin.

## Result (2026-12-04)

`./build.sh` takes about 2 minutes. The region (SLICE_X26Y60:SLICE_X33Y119 in clock
region X1Y1) snaps to tile columns 292..313, rows 125..185: 420 SLICEs, 24
RAMB18, 48 DSP48E2. Snapping drops a CLEL_R column on its left edge and the two
config columns inside it. Static gets 13 pins (8 in, 4 out, 1 clock on an HDISTR
track).

| Check | Result |
|---|---|
| Static FASM sets nothing in the region | pass (2 HDISTR `USED` bits on its own clock pin, allowed) |
| Module A / B / C sets nothing outside it | pass (176 / 237 / 40959 lines) |
| Modules share only partition pins with static | pass (9 / 7 / 7 wires) |
| static+A vs static+B frames | 235 words in 110 frames differ, all inside the region |

Module C fills all 7 owned CLE columns, on both sides of the config columns, and
its one clock pin feeds leaf buffers in all 5 of the region's `RCLK_INT` tiles.

prjuray drops 18 of 1383 features when assembling each image: clock-spine
`HDISTR` bits in tile types it has no segbits for (`RCLK_CLEM_CLKBUF_L`,
`RCLK_RCLK_XIPHY_INNER_FT`, `RCLK_INTF_LEFT_TERM_ALTO`), the gap
`kv260_pmod_blink/build.sh` describes. Both images lose the same ones, so the
frame check holds, but a board run depends on that clock path working.

## Not done

- **Partial bitstream.** Writing one means copying the UltraScale+ partial packet
  sequence from a real Vivado-made K26 partial, decoded, not reconstructing it
  from memory.
- **Hardware.** `G11` is a test clock that nothing on the KV260 drives (see
  `kv260_pmod_blink/kv260_pmod.xdc`); a board run needs PS8 `pl_clk0`.
- **Timing across the boundary.** Plug pins are ignored by timing analysis, so a
  path from static through a partition pin into a module is not checked.
- **No Vivado comparison.** The snapping rule and the pin scheme follow UG909's
  text, not a Vivado run, and `pr_check.py` applies the same rule, so it cannot
  catch a wrong one.
- **Studio** does not use this yet: its generated top is flattened with no black
  box, and the browser's wasm nextpnr does not have the patch.
- One reconfigurable region per build (other pblocks get a warning); regions at
  most one clock region tall when a clock crosses (an error otherwise); no `CLOCKREGION_` ranges; no expanded routing footprint
  (`CONTAIN_ROUTING` is strict).
