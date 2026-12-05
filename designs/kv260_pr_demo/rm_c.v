// Module C: fills most of the region, to show one HDISTR partition pin clocks
// every column of it. A 2400-cell rule-90 automaton: one LUT and one FF per
// cell, about 300 of the region's 420 SLICEs. cnt seeds the left edge.
module rp (
    input  wire       clk,
    input  wire [7:0] cnt,
    output reg  [3:0] led
);
    localparam N = 2400;
    reg [N-1:0] r = {N{1'b0}};
    integer i;
    always @(posedge clk) begin
        r[0] <= cnt[0] ^ r[1];
        for (i = 1; i < N - 1; i = i + 1)
            r[i] <= r[i-1] ^ r[i+1];
        r[N-1] <= r[N-2] ^ cnt[7];
        led <= {r[N-1], r[N/2], r[N/4], r[3*N/4]};
    end
endmodule
