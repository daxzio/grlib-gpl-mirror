# NOEL-V SoC (designs/noelv-generic) in Verilog only, with a hello-world cocotb test. See README.md.
#   make sim SIM=icarus
#   make sim SIM=xezim [XEZIM_BIN=PATH]
#   make netlist      rebuild rtl/netlist.v from the VHDL (GHDL)
#   make firmware     rebuild firmware/*.srec (RISC-V gcc)
#   make check        compare with the VHDL (after make netlist; Yosys, GHDL, Icarus)
SIM ?= icarus
TOPLEVEL_LANG = verilog
COCOTB_TOPLEVEL = dut
COCOTB_TEST_MODULES = test_dut
GRLIB ?= $(abspath ../..)
XEZIM_BIN ?= xezim
OUT := $(CURDIR)/out
FW := $(CURDIR)/firmware
SIM_BUILD = sim_build_$(SIM)
export COCOTB_RESULTS_FILE = results_$(SIM).xml
export UART_SCALER = 1
VERILOG_SOURCES := $(wildcard $(CURDIR)/rtl/*.v)

.DEFAULT_GOAL := sim
ifneq ($(filter firmware netlist check,$(MAKECMDGOALS)),)
# These need no simulator set up.
else ifeq ($(SIM),xezim)
# cocotb has no makefile for xezim, which loads cocotb's VPI library for Icarus.
PYTHON_BIN := $(shell cocotb-config --python-bin)
include $(shell cocotb-config --makefiles)/Makefile.inc
VPI := $(shell cocotb-config --lib-name-path vpi icarus)
$(COCOTB_RESULTS_FILE):
	LD_LIBRARY_PATH=$$(cocotb-config --lib-dir):$$LD_LIBRARY_PATH \
	COCOTB_TEST_MODULES=$(COCOTB_TEST_MODULES) COCOTB_TOPLEVEL=dut TOPLEVEL_LANG=verilog PYTHONPATH=$(CURDIR):$$PYTHONPATH \
	$(XEZIM_BIN) --sv2017 --vpi-lib $(firstword $(wildcard $(VPI).vpl) $(VPI)) --module-timescale 1ns/1ps \
	  --max-time 10s -s dut -g/dut/romfile='"$(FW)/prom.srec"' -g/dut/ramfile='"$(FW)/ram.srec"' $(VERILOG_SOURCES)
	$(call check_results)
else
COMPILE_ARGS += -Pdut.romfile='"$(FW)/prom.srec"' -Pdut.ramfile='"$(FW)/ram.srec"'
include $(shell cocotb-config --makefiles)/Makefile.sim
endif

### Firmware: GRLIB's boot PROM and hello.c, as S-records for ahbram_sim ###
RISCV ?= riscv32-unknown-elf-
# Also with a riscv32 compiler: it generates RV64 code, and no library is used.
FW_CFLAGS = -march=rv64ima_zicsr_zifencei -mabi=lp64 -mcmodel=medany -static -O2 -Wall \
	-ffreestanding -fno-tree-loop-distribute-patterns -nostdlib -DUART_SCALER=$(UART_SCALER)
SREC = $(RISCV)objcopy --srec-len=16 --srec-forceS3 --gap-fill=0 -O srec \
	--remove-section=.comment --remove-section=.riscv.attributes
SYSTEST := $(GRLIB)/software/noelv/systest
firmware:
	mkdir -p $(OUT)
	$(RISCV)gcc $(FW_CFLAGS) -Wl,--no-gc-sections -T$(SYSTEST)/prom.link $(SYSTEST)/prom.S -o $(OUT)/prom.elf
	$(RISCV)gcc $(FW_CFLAGS) -T$(FW)/hello.ld $(FW)/hello.c -o $(OUT)/ram.elf
	cd $(OUT) && $(SREC) prom.elf prom.srec && $(SREC) ram.elf ram.srec      # the header has the name as given
	install -m 644 $(OUT)/prom.srec $(OUT)/ram.srec $(FW)/

### Netlist: GHDL synthesis of noelvmp, then tools/netlist.py ###
DESIGN := $(GRLIB)/designs/noelv-generic
GHDL_FLAGS = --std=93c --ieee=synopsys -fexplicit --mb-comments -Wno-binding -Wno-hide -Wno-runtime-error
# Left out: axi4mux.vhd (undeclared signal) and axi4mem.vhd (package not in the GPL release) do not
# compile and are not used here; sparc/cpu_disas.vhd has the entity name of riscv/cpu_disas.vhd.
SKIP = axi/axi4mux.vhd|sim/axi4mem.vhd|sparc/cpu_disas.vhd|tb/testbench.vhd
netlist:
	mkdir -p $(OUT)/grlib $(OUT)/ghdl
	cd $(OUT)/grlib && env -u MAKEFLAGS -u MAKELEVEL $(MAKE) -f $(DESIGN)/Makefile GRLIB=$(GRLIB) BASE_DIR=$(DESIGN) scripts > scripts.log
	cd $(OUT)/ghdl && awk '$$NF !~ "($(SKIP))$$" && match($$0, /--work=[a-z0-9_]+/) && $$NF ~ /\.vhd$$/ \
	  { print substr($$0, RSTART, RLENGTH), $$NF }' ../grlib/make.nvc | \
	  while read -r lib file; do ghdl -a $(GHDL_FLAGS) $$lib $$file || exit 1; done
	cd $(OUT)/ghdl && ghdl --synth $(GHDL_FLAGS) --out=verilog noelvmp > $(OUT)/noelvmp.v 2> $(OUT)/synth.log
	python3 tools/netlist.py $(OUT)/noelvmp.v $(OUT)/netlist.v
	{ echo '// Generated from the GRLIB VHDL by "make netlist" (ghdl --synth, tools/netlist.py). Do not edit.'; \
	  echo '// Part of GRLIB, Copyright (C) Frontgrade Gaisler and predecessors, GNU GPL version 2.'; \
	  cat $(OUT)/netlist.v; } > rtl/netlist.v
check:
	python3 tools/check_netlist.py $(OUT)/noelvmp.v rtl/netlist.v $(OUT)/check -m '^(?!iunv_|plic_encoder_)'
	parity/run.sh
.PHONY: firmware netlist check
