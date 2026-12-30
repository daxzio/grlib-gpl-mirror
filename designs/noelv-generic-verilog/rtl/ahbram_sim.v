// AHB RAM for simulation, loaded from an S-record file.
// Translated from GRLIB lib/gaisler/sim/ahbram_sim.vhd (GPL v2, Frontgrade Gaisler).
// Only the configuration noelvmp uses: pipe = 0, 128-bit bus and memory, CORE_ACDM = 0,
// no synchronous reset of all registers.
//
// hsel is "0 to 15" in VHDL: hsel(0) is bit 15 here.
module ahbram_sim #(
    parameter HINDEX = 0,
    parameter [11:0] HADDR = 12'h000,
    parameter [11:0] HMASK = 12'hfff,
    parameter KBYTES = 1,
    parameter FNAME = "ram.srec"
) (
    input  wire         rst,
    input  wire         clk,
    input  wire [15:0]  ahbsi_hsel,
    input  wire [31:0]  ahbsi_haddr,
    input  wire         ahbsi_hwrite,
    input  wire [1:0]   ahbsi_htrans,
    input  wire [2:0]   ahbsi_hsize,
    input  wire [127:0] ahbsi_hwdata,
    input  wire         ahbsi_hready,
    input  wire         ahbsi_endian,
    output wire         ahbso_hready,
    output wire [1:0]   ahbso_hresp,
    output wire [127:0] ahbso_hrdata,
    output wire [15:0]  ahbso_hsplit,
    output wire [63:0]  ahbso_hirq,
    output wire [255:0] ahbso_hconfig,
    output wire [3:0]   ahbso_hindex
);
    localparam ABITS = $clog2(KBYTES) + 6;     // address bits of a 128-bit word
    localparam ABYTE = ABITS + 4;              // address bits of a byte
    localparam [4:0] VERSION = ABYTE;

    // Plug and play words 0 (device) and 4 (memory bar); word 0 is on the left.
    assign ahbso_hconfig = {8'h01, 12'h00e, 2'b00, VERSION, 5'b00000, 96'd0,
                            HADDR, 4'b0011, HMASK, 4'b0010, 96'd0};
    assign ahbso_hindex = HINDEX;
    assign ahbso_hresp  = 2'b00;
    assign ahbso_hsplit = 16'd0;
    assign ahbso_hirq   = 64'd0;

    reg             hwrite, hready, hsel;
    reg [ABYTE-1:0] addr;
    reg [2:0]       size;
    reg             v_hwrite, v_hready, v_hsel;
    reg [ABYTE-1:0] v_addr;
    reg [2:0]       v_size;

    reg [127:0]     ram [0:(1 << ABITS)-1];
    reg [ABITS-1:0] read_address;
    reg [127:0]     ramdata;
    reg [ABITS-1:0] ramaddr;
    reg [15:0]      write;
    reg [127:0]     seldata;

    function [127:0] reversebytes(input [127:0] d);
        integer k;
        for (k = 0; k < 16; k = k + 1) reversebytes[k*8 +: 8] = d[(15-k)*8 +: 8];
    endfunction

    always @* begin
        v_hwrite = hwrite; v_hready = 1'b1; v_hsel = hsel; v_addr = addr; v_size = size;
        write = 16'd0;
        ramaddr = (hwrite | ~hready) ? addr[ABYTE-1:4] : ahbsi_haddr[ABYTE-1:4];

        if (ahbsi_hready) begin
            v_addr   = ahbsi_haddr[ABYTE-1:0];
            v_hsel   = ahbsi_hsel[15-HINDEX] & ahbsi_htrans[1];
            v_size   = ahbsi_hsize;
            v_hwrite = ahbsi_hwrite & v_hsel;
        end

        if (hwrite) begin
            case (size)
                3'b000:  write = 16'h8000 >> addr[3:0];
                3'b001:  write = 16'hc000 >> {addr[3:1], 1'b0};
                3'b010:  write = 16'hf000 >> {addr[3:2], 2'b00};
                3'b011:  write = 16'hff00 >> {addr[3], 3'b000};
                3'b100:  write = 16'hffff;
                default: write = 16'h0000;
            endcase
            v_hready = ~(v_hsel & ~ahbsi_hwrite);
            v_hwrite = v_hwrite & v_hready;
        end

        // Accesses narrower than the bus are repeated on all lanes.
        case (size)
            3'b100:  seldata = ramdata;
            3'b011:  seldata = {2{addr[3] ? ramdata[63:0] : ramdata[127:64]}};
            default: seldata = {4{ramdata[(3-addr[3:2])*32 +: 32]}};
        endcase

        if (!rst) begin
            v_hwrite = 1'b0; v_hready = 1'b1;
        end
    end

    assign ahbso_hrdata = ahbsi_endian ? reversebytes(seldata) : seldata;
    assign ahbso_hready = hready;
    wire [127:0] hwdata = ahbsi_endian ? reversebytes(ahbsi_hwdata) : ahbsi_hwdata;

    always @(posedge clk) begin
        hwrite <= v_hwrite; hready <= v_hready; hsel <= v_hsel; addr <= v_addr; size <= v_size;
    end

    // As in VHDL the read data change on the falling edge, half a cycle after read_address.
    reg first;
    initial first = 1'b1;
    integer i;
    always @(clk) begin
        if (clk) begin
            for (i = 0; i < 16; i = i + 1)
                if (write[i]) ram[ramaddr][i*8 +: 8] = hwdata[i*8 +: 8];
            read_address <= ramaddr;
        end
        if (!rst && first) begin
            load;
            first = 1'b0;
        end
        ramdata <= ram[read_address];
    end

    // ---- S-record file ----
    integer fd, ch, n, k;
    reg [31:0]  recaddr, word;
    reg [ABYTE-3:0] wa;                 // word address
    task gethex(input integer digits, output [31:0] value);
        integer c, j;
        begin
            value = 32'd0;
            for (j = 0; j < digits; j = j + 1) begin
                c = $fgetc(fd);
                if (c >= "0" && c <= "9")      c = c - "0";
                else if (c >= "A" && c <= "F") c = c - "A" + 10;
                else if (c >= "a" && c <= "f") c = c - "a" + 10;
                else begin
                    $display("%m: bad S-record in %0s", FNAME);
                    $finish;
                end
                value = {value[27:0], c[3:0]};
            end
        end
    endtask
    task load;
        reg [31:0] rtype, len;
        begin
            for (k = 0; k < (1 << ABITS); k = k + 1) ram[k] = 128'd0;
            fd = $fopen(FNAME, "r");
            if (fd == 0) begin
                $display("%m: cannot open %0s", FNAME);
                $finish;
            end
            ch = $fgetc(fd);
            while (ch != -1) begin
                if (ch == "S" || ch == "s") begin
                    gethex(1, rtype);
                    gethex(2, len);
                    if (rtype >= 1 && rtype <= 3) begin
                        gethex(2*rtype + 2, recaddr);
                        // The VHDL model drops address bits from ABITS+2 up, and 1 to 3 last bytes.
                        wa = recaddr[ABITS+1:2];
                        n = (len - rtype - 2) / 4;
                        for (k = 0; k < n; k = k + 1) begin
                            gethex(8, word);
                            ram[wa[ABYTE-3:2]][(3-wa[1:0])*32 +: 32] = word;
                            wa = wa + 1'b1;
                        end
                    end
                end
                while (ch != -1 && ch != "\n") ch = $fgetc(fd);
                if (ch != -1) ch = $fgetc(fd);
            end
            $fclose(fd);
        end
    endtask
endmodule
