// The bench of tb.vhd for rtl/ahbram_sim.v.
module tb;
    parameter fname = "ram.srec";
    reg clk = 0, rst = 0, hwrite = 0, hready = 0, endian = 0;
    reg [15:0] hsel = 0; reg [31:0] haddr = 0; reg [1:0] htrans = 0; reg [2:0] hsize = 0; reg [127:0] hwdata = 0;
    wire o_hready; wire [127:0] o_hrdata; wire [255:0] o_hconfig;
    ahbram_sim #(.HINDEX(1), .HADDR(12'hc00), .HMASK(12'he00), .KBYTES(16), .FNAME(fname)) dut (
        .rst(rst), .clk(clk), .ahbsi_hsel(hsel), .ahbsi_haddr(haddr), .ahbsi_hwrite(hwrite), .ahbsi_htrans(htrans),
        .ahbsi_hsize(hsize), .ahbsi_hwdata(hwdata), .ahbsi_hready(hready), .ahbsi_endian(endian),
        .ahbso_hready(o_hready), .ahbso_hresp(), .ahbso_hrdata(o_hrdata), .ahbso_hsplit(), .ahbso_hirq(),
        .ahbso_hconfig(o_hconfig), .ahbso_hindex());
    reg [63:0] l; reg [13:0] a; integer n, k, sz;
    initial begin
        l = 64'h0123456789abcdef;
        #1 $display("TRACE cfg %h", o_hconfig);
        for (n = 0; n < 40000; n = n + 1) begin
            for (k = 0; k < 7; k = k + 1) l = {l[62:0], l[63] ^ l[62] ^ l[60] ^ l[59]};
            if (n == 4) rst = 1;
            sz = l[2:0]; if (sz > 4) sz = 4;
            a = l[16:3]; if (l[20]) a[13:9] = 0;
            a = (a >> sz) << sz;
            hsel = 0; hsel[14] = l[21] | l[22];
            haddr = {18'h30000, a}; hsize = sz;
            hwrite = l[23]; htrans = {l[24] | l[25], l[26]};
            hwdata = {l ^ 64'h5a5a5a5a3c3c3c3c, l};
            endian = n >= 20000;
            #1 hready = o_hready; #1;
            if (n == 0) hready = 1;
            clk = 1; #5 clk = 0; #5;
            if (n > 8) if (o_hready) $display("TRACE 1 %h", o_hrdata); else $display("TRACE 0");
        end
        $finish;
    end
endmodule
