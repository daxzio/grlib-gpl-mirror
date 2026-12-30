#!/bin/bash
# Compare rtl/ahbram_sim.v (Icarus) with GRLIB's ahbram_sim.vhd (GHDL) on the same traffic.
# Needs out/ghdl, which "make netlist" leaves behind.
set -e
cd "$(dirname "$0")"; here=$PWD; w=$here/../out/parity; mkdir -p "$w"
srec=$(realpath ../firmware/ram.srec)
f="--std=93c --ieee=synopsys -fexplicit --mb-comments"
iverilog -g2012 -s tb -Ptb.fname="\"$srec\"" -o "$w/tb.vvp" tb.v ../rtl/ahbram_sim.v
vvp "$w/tb.vvp" | grep -o 'TRACE.*' > "$w/verilog.txt"
(cd ../out/ghdl && ghdl -a $f --workdir="$w" -P. "$here/tb.vhd" && ghdl --elab-run $f --workdir="$w" -P. tb -gfname="$srec" --ieee-asserts=disable 2>&1) | grep -o 'TRACE.*' > "$w/vhdl.txt"
cmp "$w/vhdl.txt" "$w/verilog.txt" && echo "SAME: $(wc -l < "$w/vhdl.txt") lines"
