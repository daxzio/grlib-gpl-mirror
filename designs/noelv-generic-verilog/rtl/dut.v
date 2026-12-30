// cocotb top level: the NOEL-V SoC with its simulation memories, and the pins the test does
// not use tied off. Its programs are in ../firmware.
module dut #(
    parameter romfile = "prom.srec",
    parameter ramfile = "ram.srec"
) (
    input  wire clk,
    input  wire resetn,
    input  wire uart_rx,
    output wire uart_tx,
    output wire cpu0errn          // low when the core stops in error mode
);
    wire [19:0] gpio;
    wire emdio, errn;
    genvar i;
    generate for (i = 0; i < 20; i = i + 1) begin : pull
        pulldown (gpio[i]);
    end endgenerate
    pullup (emdio);
    pullup (errn);                // open drain
    assign cpu0errn = errn;

    noelvmp #(.romfile(romfile), .ramfile(ramfile)) soc (
        .reset(resetn), .clk(clk), .gpio(gpio),
        .emdio(emdio), .etx_clk(1'b0), .erx_clk(1'b0), .erxd(4'b0000), .erx_dv(1'b0),
        .erx_er(1'b0), .erx_col(1'b0), .erx_crs(1'b0), .etxd(), .etx_en(), .etx_er(), .emdc(),
        .emdintn(1'b1), .uart_rx(uart_rx), .uart_tx(uart_tx), .uart_ctsn(1'b0), .uart_rtsn(),
        .duart_rx(1'b1), .duart_tx(), .dmen(1'b1), .dmbreak(1'b0), .dmreset(), .cpu0errn(errn));
endmodule
