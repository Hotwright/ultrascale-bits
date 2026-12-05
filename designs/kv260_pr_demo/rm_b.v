// Module B: one lit LED walking, stepped by counter bit 5.
module rp (
    input  wire       clk,
    input  wire [7:0] cnt,
    output reg  [3:0] led
);
    always @(posedge clk)
        led <= 4'b0001 << cnt[6:5];
endmodule
