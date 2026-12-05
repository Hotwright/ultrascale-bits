// Module A: the top four counter bits, registered.
module rp (
    input  wire       clk,
    input  wire [7:0] cnt,
    output reg  [3:0] led
);
    always @(posedge clk)
        led <= cnt[7:4];
endmodule
