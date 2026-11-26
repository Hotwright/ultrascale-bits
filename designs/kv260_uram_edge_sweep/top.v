// KV260 board test: does every URAM288 site run on the clock edge nextpnr
// intends? The URAM twin of kv260_bram_edge_sweep: 64 RAMs of 4096 x 12 in
// the dp_mem shape (one write port, one registered read port), RAM i pinned
// to line i of sites.txt. URAM has no init, so after a clear each RAM spends
// 4096 cycles writing mem[a] = a, then reads a shared counter's address every
// clock and keeps three sticky flags: right (the address before the edge),
// address + 1 (the other edge), anything else.
//   0x1000  0x5D9B0004        0x1004  cycles checked
//   0x1008/0x100C right flags   0x1010/0x1014 plus-1 flags   0x1018/0x101C other
//   any write: clear and rewrite
//
// Result, 2026-11-26, as nextpnr wrote it: 64 of 64 right (all in clock-region
// column X2, where RAMB18s were wrong; see kv260_bram_edge_sweep).
module top (output wire [7:0] pmod);
    localparam N = 64;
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
    reg  [11:0] c = 0, cp = 0, cn = 1;
    reg  [1:0]  ph = 0;          // 0 write pass, 1 settle, 2 check
    reg  [31:0] n = 0;
    always @(posedge clk) begin
        c <= c + 1'b1; cp <= c; cn <= c + 1'b1;
        if (clr || !rstn) begin ph <= 0; c <= 0; end
        else if (ph != 2 && c == 12'hFFF) ph <= ph + 1'b1;
        if (clr) n <= 0; else if (ph == 2) n <= n + 1;
    end
    wire we = (ph == 0);
    wire chk = (ph == 2);

    reg [N-1:0] ok = 0, plus = 0, other = 0;
    genvar i;
    generate for (i = 0; i < N; i = i + 1) begin : g
        (* ram_style = "ultra" *) reg [11:0] m [0:4095];
        reg [11:0] q;
        always @(posedge clk) begin
            if (we) m[c] <= c;
            q <= m[c];
        end
        always @(posedge clk)
            if (clr) begin ok[i] <= 0; plus[i] <= 0; other[i] <= 0; end
            else if (chk) begin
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
    always @(posedge clk) begin
        arready <= 1'b0;
        if (arvalid && !arready && !rvalid) begin
            arready <= 1'b1; rvalid <= 1'b1;
            case (araddr[5:2])
                4'd0: rdata <= 32'h5D9B0004;  4'd1: rdata <= n;
                4'd2: rdata <= ok[31:0];      4'd3: rdata <= ok[63:32];
                4'd4: rdata <= plus[31:0];    4'd5: rdata <= plus[63:32];
                4'd6: rdata <= other[31:0];   4'd7: rdata <= other[63:32];
                default: rdata <= 32'hdeadbeef;
            endcase
        end
        if (rvalid && rready) rvalid <= 1'b0;
    end
    assign pmod = {n[24], 7'd0};
endmodule
