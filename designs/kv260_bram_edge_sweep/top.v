// KV260 board test: which RAMB18 sites run on the clock edge nextpnr intends?
//
// kv260_bram_hold_test checks two RAMs; this one puts a 512 x 9 RAM (one write
// port, never used, and one registered read port: the dp_mem shape) on every
// one of the 288 RAMB18 sites. build.sh pins RAM i to site i of sites.txt. A
// shared counter drives every read address, mem[a] = a, and each RAM keeps
// three sticky flags: it read the address its flip-flops held before the edge
// (right), it read address + 1 (the RAM ran on the other edge), or anything
// else. Behind the zynq-ps8 bridge at 0xA000_0000:
//   0x1000  0x5D9B0003        0x1004  cycles checked
//   0x1008 + 4w  right  flags, RAMs 32w..32w+31 (w = 0..8)
//   0x102C + 4w  plus-1 flags
//   0x1050 + 4w  other  flags
//   any write: clear the flags and the count
//
// Result, 2026-11-26, as nextpnr wrote it: clock-region column X1 (BRAM_X19)
// 96 of 96 right; column X2 (BRAM_X33, BRAM_X37) 192 of 192 read address + 1.
// With hotc's examples/noisa_pnr/k26/fix_fasm.py run on top.filtered.fasm
// before make_bitstream.sh: 288 of 288 right.
module top (output wire [7:0] pmod);
    localparam N = 288;
    wire [3:0] plclk;
    wire clk;
    PS8     ps8_board_clk     (.PLCLK(plclk));
    BUFG_PS bufg_ps_board_clk (.I(plclk[0]), .O(clk));

    reg [3:0] por = 4'd0;
    always @(posedge clk) if (!por[3]) por <= por + 4'd1;
    wire rstn = por[3];

    wire [31:0] awaddr, wdata, araddr;
    wire [3:0]  wstrb;
    wire        awvalid, wvalid, bready, arvalid, rready, bad_access;
    reg         awready = 1'b0, wready = 1'b0, bvalid = 1'b0, arready = 1'b0, rvalid = 1'b0;
    reg  [31:0] rdata = 32'd0;

    ps8_axil ps (
        .m_axi_aclk(clk), .m_axi_aresetn(rstn),
        .m_axi_awaddr(awaddr), .m_axi_awvalid(awvalid), .m_axi_awready(awready),
        .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wvalid(wvalid), .m_axi_wready(wready),
        .m_axi_bresp(2'b00), .m_axi_bvalid(bvalid), .m_axi_bready(bready),
        .m_axi_araddr(araddr), .m_axi_arvalid(arvalid), .m_axi_arready(arready),
        .m_axi_rdata(rdata), .m_axi_rresp(2'b00), .m_axi_rvalid(rvalid), .m_axi_rready(rready),
        .irq(16'd0), .bad_access(bad_access));

    wire clr = awvalid && wvalid && !awready && !bvalid;
    reg  [8:0] c = 9'd0, cp = 9'd0, cn = 9'd1;
    reg  [2:0] warm = 3'd0;
    reg  [31:0] n = 0;
    always @(posedge clk) begin
        c <= c + 1'b1; cp <= c; cn <= c + 1'b1;
        if (clr) warm <= 0; else if (!warm[2]) warm <= warm + 1'b1;
        if (clr) n <= 0; else if (warm[2]) n <= n + 1;
    end

    reg [N-1:0] ok = 0, plus = 0, other = 0;
    genvar i;
    generate for (i = 0; i < N; i = i + 1) begin : g
        reg [8:0] m [0:511];
        initial $readmemh("addr9.hex", m);
        reg [8:0] q;
        // the write port is there so yosys keeps a RAM; an AXI write with
        // address bit 20 set would use it, and the test never sends one
        always @(posedge clk) if (awvalid && wvalid && awaddr[20] && awaddr[11:3] == i) m[awaddr[19:11]] <= wdata[8:0];
        always @(posedge clk) q <= m[c];
        always @(posedge clk)
            if (clr) begin ok[i] <= 0; plus[i] <= 0; other[i] <= 0; end
            else if (warm[2]) begin
                if (q == cp) ok[i] <= 1;
                else if (q == cn) plus[i] <= 1;
                else other[i] <= 1;
            end
    end endgenerate

    always @(posedge clk) begin
        awready <= 1'b0; wready <= 1'b0;
        if (clr) begin awready <= 1'b1; wready <= 1'b1; bvalid <= 1'b1; end
        if (bvalid && bready) bvalid <= 1'b0;
    end
    wire [5:0] k = araddr[7:2];
    always @(posedge clk) begin
        arready <= 1'b0;
        if (arvalid && !arready && !rvalid) begin
            arready <= 1'b1; rvalid <= 1'b1;
            if (k == 0) rdata <= 32'h5D9B0003;
            else if (k == 1) rdata <= n;
            else if (k < 11) rdata <= ok[(k - 2) * 32 +: 32];
            else if (k < 20) rdata <= plus[(k - 11) * 32 +: 32];
            else if (k < 29) rdata <= other[(k - 20) * 32 +: 32];
            else rdata <= 32'hdeadbeef;
        end
        if (rvalid && rready) rvalid <= 1'b0;
    end
    assign pmod = {n[24], 7'd0};
endmodule
