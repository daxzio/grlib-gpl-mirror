// NOEL-V SoC top level: pads, clock, processor subsystem, simulation memories.
// Translated from GRLIB designs/noelv-generic/rtl/noelvmp.vhd (GPL v2, Frontgrade Gaisler), for the
// configuration the test uses: generic technology pads, AHB memory (CFG_L2_AXI = 0), Ethernet.
// Not translated: boot message. The \record[field] port names are those GHDL gives noelvcore.
module noelvmp #(
    parameter ramfile = "ram.srec",
    parameter romfile = "prom.srec"
) (
    input  wire        reset,
    input  wire        clk,
    inout  wire [19:0] gpio,
    inout  wire        emdio,
    input  wire        etx_clk,
    input  wire        erx_clk,
    input  wire [3:0]  erxd,
    input  wire        erx_dv,
    input  wire        erx_er,
    input  wire        erx_col,
    input  wire        erx_crs,
    output wire [3:0]  etxd,
    output wire        etx_en,
    output wire        etx_er,
    output wire        emdc,
    input  wire        emdintn,
    input  wire        uart_rx,
    output wire        uart_tx,
    input  wire        uart_ctsn,
    output wire        uart_rtsn,
    input  wire        duart_rx,
    output wire        duart_tx,
    input  wire        dmen,
    input  wire        dmbreak,
    output wire        dmreset,
    output wire        cpu0errn
);
    wire        clkm = clk;             // clkgen, generic technology
    wire        rstn;
    wire [19:0] gpio_o, gpio_oe;
    wire        lcpu0errn;
    wire [7:0]  txd;
    wire        mdio_o, mdio_oe;

    wire [15:0]  memi_hsel;
    wire [31:0]  memi_haddr;
    wire         memi_hwrite;
    wire [1:0]   memi_htrans;
    wire [2:0]   memi_hsize;
    wire [127:0] memi_hwdata;
    wire         memi_hready;
    wire         memi_endian;
    wire         memo_hready;
    wire [1:0]   memo_hresp;
    wire [127:0] memo_hrdata;
    wire [15:0]  memo_hsplit;
    wire [63:0]  memo_hirq;
    wire [255:0] memo_hconfig;
    wire [3:0]   memo_hindex;
    wire [15:0]  romi_hsel;
    wire [31:0]  romi_haddr;
    wire         romi_hwrite;
    wire [1:0]   romi_htrans;
    wire [2:0]   romi_hsize;
    wire [127:0] romi_hwdata;
    wire         romi_hready;
    wire         romi_endian;
    wire         romo_hready;
    wire [1:0]   romo_hresp;
    wire [127:0] romo_hrdata;
    wire [15:0]  romo_hsplit;
    wire [63:0]  romo_hirq;
    wire [255:0] romo_hconfig;
    wire [3:0]   romo_hindex;

    // Pads. Output enables are active low (padoen_polarity of the generic technology is 0).
    genvar i;
    generate for (i = 0; i < 20; i = i + 1) begin : gpio_pads
        assign gpio[i] = ~gpio_oe[i] ? gpio_o[i] : 1'bz;
    end endgenerate
    assign emdio    = ~mdio_oe ? mdio_o : 1'bz;
    assign cpu0errn = ~lcpu0errn ? 1'b0 : 1'bz;
    assign etxd     = txd[3:0];

    noelvcore core0 (
        .clkm(clkm), .resetn(reset), .lock(1'b1), .rstno(rstn),
        .dmen(dmen), .dmbreak(dmbreak), .dmreset(dmreset), .cpu0errn(lcpu0errn),
        .gpio_i(gpio), .gpio_o(gpio_o), .gpio_oe(gpio_oe),
        .uart_rx(uart_rx), .uart_ctsn(uart_ctsn), .uart_tx(uart_tx), .uart_rtsn(uart_rtsn),
        .duart_rx(duart_rx), .duart_tx(duart_tx),
        // JTAG is not connected in the VHDL top level either
        .tck(1'b0), .tms(1'b0), .tdi(1'b0), .tdo(),
        // the AXI port is not used
        .\mem_aximi[aw][ready] (1'd0),
        .\mem_aximi[w][ready] (1'd0),
        .\mem_aximi[b][id] (4'd0),
        .\mem_aximi[b][resp] (2'd0),
        .\mem_aximi[b][valid] (1'd0),
        .\mem_aximi[ar][ready] (1'd0),
        .\mem_aximi[r][id] (4'd0),
        .\mem_aximi[r][data] (128'd0),
        .\mem_aximi[r][resp] (2'd0),
        .\mem_aximi[r][last] (1'd0),
        .\mem_aximi[r][valid] (1'd0),
        .\mem_ahbsi0[hsel] (memi_hsel),
        .\mem_ahbsi0[haddr] (memi_haddr),
        .\mem_ahbsi0[hwrite] (memi_hwrite),
        .\mem_ahbsi0[htrans] (memi_htrans),
        .\mem_ahbsi0[hsize] (memi_hsize),
        .\mem_ahbsi0[hwdata] (memi_hwdata),
        .\mem_ahbsi0[hready] (memi_hready),
        .\mem_ahbsi0[endian] (memi_endian),
        .\mem_ahbso0[hready] (memo_hready),
        .\mem_ahbso0[hresp] (memo_hresp),
        .\mem_ahbso0[hrdata] (memo_hrdata),
        .\mem_ahbso0[hsplit] (memo_hsplit),
        .\mem_ahbso0[hirq] (memo_hirq),
        .\mem_ahbso0[hconfig] (memo_hconfig),
        .\mem_ahbso0[hindex] (memo_hindex),
        .\rom_ahbsi1[hsel] (romi_hsel),
        .\rom_ahbsi1[haddr] (romi_haddr),
        .\rom_ahbsi1[hwrite] (romi_hwrite),
        .\rom_ahbsi1[htrans] (romi_htrans),
        .\rom_ahbsi1[hsize] (romi_hsize),
        .\rom_ahbsi1[hwdata] (romi_hwdata),
        .\rom_ahbsi1[hready] (romi_hready),
        .\rom_ahbsi1[endian] (romi_endian),
        .\rom_ahbso1[hready] (romo_hready),
        .\rom_ahbso1[hresp] (romo_hresp),
        .\rom_ahbso1[hrdata] (romo_hrdata),
        .\rom_ahbso1[hsplit] (romo_hsplit),
        .\rom_ahbso1[hirq] (romo_hirq),
        .\rom_ahbso1[hconfig] (romo_hconfig),
        .\rom_ahbso1[hindex] (romo_hindex),
        .\mem_apbo0[prdata] (32'd0),
        .\mem_apbo0[pirq] (64'd0),
        .\mem_apbo0[pconfig] (64'd0),
        .\mem_apbo0[pindex] (4'd0),
        .\eth_apbo[prdata] (32'd0),
        .\eth_apbo[pirq] (64'd0),
        .\eth_apbo[pconfig] (64'd0),
        .\eth_apbo[pindex] (4'd0),
        .\ethi[gtx_clk] (1'b0),
        .\ethi[rmii_clk] (1'b0),
        .\ethi[tx_clk] (etx_clk),
        .\ethi[tx_clk_90] (1'b0),
        .\ethi[tx_clk_100] (1'b0),
        .\ethi[tx_clk_50] (1'b0),
        .\ethi[tx_clk_25] (1'b0),
        .\ethi[tx_dv] (1'b0),
        .\ethi[rx_clk] (erx_clk),
        .\ethi[rxd] ({4'd0, erxd}),
        .\ethi[rx_dv] (erx_dv),
        .\ethi[rx_er] (erx_er),
        .\ethi[rx_col] (erx_col),
        .\ethi[rx_crs] (erx_crs),
        .\ethi[rx_en] (1'b0),
        .\ethi[mdio_i] (emdio),
        .\ethi[mdint] (emdintn),
        .\ethi[phyrstaddr] (5'd0),
        .\ethi[edcladdr] (4'd0),
        .\ethi[edclsepahb] (1'b0),
        .\ethi[edcldisable] (1'b0),
        .\etho[txd] (txd),
        .\etho[tx_en] (etx_en),
        .\etho[tx_er] (etx_er),
        .\etho[mdc] (emdc),
        .\etho[mdio_o] (mdio_o),
        .\etho[mdio_oe] (mdio_oe)
    );

    ahbram_sim #(.HINDEX(0), .HADDR(12'h000), .HMASK(12'h800), .KBYTES(16384), .FNAME(ramfile)) mem_ram (
        .rst(rstn), .clk(clkm),
        .ahbsi_hsel(memi_hsel),
        .ahbsi_haddr(memi_haddr),
        .ahbsi_hwrite(memi_hwrite),
        .ahbsi_htrans(memi_htrans),
        .ahbsi_hsize(memi_hsize),
        .ahbsi_hwdata(memi_hwdata),
        .ahbsi_hready(memi_hready),
        .ahbsi_endian(memi_endian),
        .ahbso_hready(memo_hready),
        .ahbso_hresp(memo_hresp),
        .ahbso_hrdata(memo_hrdata),
        .ahbso_hsplit(memo_hsplit),
        .ahbso_hirq(memo_hirq),
        .ahbso_hconfig(memo_hconfig),
        .ahbso_hindex(memo_hindex));
    ahbram_sim #(.HINDEX(1), .HADDR(12'hc00), .HMASK(12'he00), .KBYTES(1024), .FNAME(romfile)) rom_ram (
        .rst(rstn), .clk(clkm),
        .ahbsi_hsel(romi_hsel),
        .ahbsi_haddr(romi_haddr),
        .ahbsi_hwrite(romi_hwrite),
        .ahbsi_htrans(romi_htrans),
        .ahbsi_hsize(romi_hsize),
        .ahbsi_hwdata(romi_hwdata),
        .ahbsi_hready(romi_hready),
        .ahbsi_endian(romi_endian),
        .ahbso_hready(romo_hready),
        .ahbso_hresp(romo_hresp),
        .ahbso_hrdata(romo_hrdata),
        .ahbso_hsplit(romo_hsplit),
        .ahbso_hirq(romo_hirq),
        .ahbso_hconfig(romo_hconfig),
        .ahbso_hindex(romo_hindex));
endmodule
