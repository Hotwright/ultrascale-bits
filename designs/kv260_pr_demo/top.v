// Static half of the partial-reconfiguration demo. u_rp is a black box here;
// rm_a.v and rm_b.v are two modules that each fill it.
module top (
    input  wire       clk,
    output wire [7:0] pmod
);
    reg [26:0] ctr = 27'd0;
    always @(posedge clk)
        ctr <= ctr + 1'b1;

    wire [3:0] led;
    rp u_rp (.clk(clk), .cnt(ctr[26:19]), .led(led));

    // Low nibble: the static counter, which must keep counting through a
    // reconfiguration. High nibble: whatever the loaded module makes of it.
    assign pmod = {led, ctr[26:23]};
endmodule
