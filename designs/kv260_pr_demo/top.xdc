set_property LOC H12 [get_ports pmod[0]]
set_property LOC E10 [get_ports pmod[1]]
set_property LOC D10 [get_ports pmod[2]]
set_property LOC C11 [get_ports pmod[3]]
set_property LOC B10 [get_ports pmod[4]]
set_property LOC E12 [get_ports pmod[5]]
set_property LOC D11 [get_ports pmod[6]]
set_property LOC B11 [get_ports pmod[7]]
set_property LOC G11 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[0]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[1]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[2]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[3]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[4]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[5]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[6]]
set_property IOSTANDARD LVCMOS33 [get_ports pmod[7]]
set_property IOSTANDARD LVCMOS33 [get_ports clk]

# The reconfigurable region: SLICE columns 26..33 of clock region X1Y1, the
# region's full height, so its RCLK row (and the leaf clock buffers) are in it.
create_pblock pblock_rp
resize_pblock [get_pblocks pblock_rp] -add {SLICE_X26Y60:SLICE_X33Y119}
add_cells_to_pblock [get_pblocks pblock_rp] [get_cells [list u_rp]]
set_property HD.RECONFIGURABLE true [get_cells [list u_rp]]
set_property SNAPPING_MODE ON [get_pblocks pblock_rp]
set_property RESET_AFTER_RECONFIG true [get_pblocks pblock_rp]
