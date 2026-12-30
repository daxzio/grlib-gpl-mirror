// JTAG TAP. The GPL release of GRLIB has only the component declaration of tap_gen, no
// architecture, so it is unbound (all outputs 'U') in the VHDL simulation too. Outputs are tied
// to "no JTAG activity"; JTAG debug does not work in either version.
module tap_gen #(
    parameter irlen = 2, idcode = 9, manf = 804, part = 0, ver = 0, trsten = 1, scantest = 0, oepol = 1
) (
    input  wire trst, tckp, tckn, tms, tdi, tapi_en1, tapi_tdo1, tapi_tdo2, testen, testrst, testoen,
    output wire tdo, tapo_tck, tapo_tdi, tapo_rst, tapo_capt, tapo_shft, tapo_upd, tapo_xsel1, tapo_xsel2,
    output wire tapo_iupd, tdoen,
    output wire [7:0] tapo_inst, tapo_ninst
);
    assign {tdo, tapo_tck, tapo_tdi, tapo_rst, tapo_capt, tapo_shft, tapo_upd, tapo_xsel1, tapo_xsel2,
            tapo_iupd, tdoen, tapo_inst, tapo_ninst} = 27'd0;
endmodule
