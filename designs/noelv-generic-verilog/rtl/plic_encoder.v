// RISC-V PLIC encoder: priority and ID of the highest pending, enabled interrupt.
// Translated from GRLIB lib/gaisler/plic/plic_encoder.vhd (GPL v2, Frontgrade Gaisler).
// VHDL compares every pair of masked priorities; a source wins when it is >= all the others.
// This compares with the maximum instead, which is the same condition.
module plic_encoder #(
    parameter nsources = 32,
    parameter ntargets = 4,
    parameter srcbits  = 6,
    parameter prbits   = 4
) (
    input  wire [nsources-1:0]        ip,
    input  wire [prbits*nsources-1:0] pr_in,
    input  wire [nsources-1:0]        enable,
    output reg  [srcbits-1:0]         id,
    output reg  [prbits-1:0]          pr_out
);
    reg [prbits*nsources-1:0] pr_ip_mask;
    reg [prbits-1:0]          max_pr;
    reg [nsources-1:0]        and_en;
    integer i;

    always @* begin
        max_pr = {prbits{1'b0}};
        for (i = 0; i < nsources; i = i + 1) begin
            pr_ip_mask[i*prbits +: prbits] = ip[i] ? pr_in[i*prbits +: prbits] : {prbits{1'b0}};
            if (pr_ip_mask[i*prbits +: prbits] > max_pr) max_pr = pr_ip_mask[i*prbits +: prbits];
        end
        for (i = 0; i < nsources; i = i + 1)
            and_en[i] = (pr_ip_mask[i*prbits +: prbits] == max_pr) & enable[i] & ip[i];

        // lowest set bit; nsources-1 when there is none
        id = nsources - 1;
        for (i = nsources - 1; i >= 0; i = i - 1)
            if (and_en[i]) id = i;
        if (id == nsources - 1 && !(ip[nsources-1] & enable[nsources-1])) id = {srcbits{1'b0}};
        pr_out = pr_ip_mask[id*prbits +: prbits];
    end
endmodule
