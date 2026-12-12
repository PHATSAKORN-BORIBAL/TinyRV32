# -----------------------------------------------------------------------------
# TinyRV32 - build and test flow (Icarus Verilog)
#
#   make compile   compile the RTL and every testbench (warnings are errors)
#   make test      compile, run every testbench, print a PASS/FAIL summary
#   make clean     remove build products
#
# Optional (extra tools, not needed for the tests):
#   make lint            Verilator -Wall lint of the RTL        (needs verilator)
#   make mutation        inject bugs, confirm the tests catch them (takes a few minutes)
#   make programs        regenerate programs/*.hex from .S      (needs RISC-V binutils)
#   make check-programs  fail if programs/*.hex are stale       (needs RISC-V binutils)
#
# Run everything from the repository root: the testbenches load programs/*.hex
# and tb/data/*.hex with paths relative to it.
# -----------------------------------------------------------------------------

IVERILOG ?= iverilog
VVP      ?= vvp
VERILATOR ?= verilator
PYTHON   ?= python3

BUILD    := build
IFLAGS   := -g2012 -Wall -I tb

# Order matters: the package must come first.
RTL := rtl/tinyrv32_pkg.sv \
       rtl/alu.sv \
       rtl/register_file.sv \
       rtl/immediate_generator.sv \
       rtl/decoder.sv \
       rtl/control_unit.sv \
       rtl/instruction_memory.sv \
       rtl/data_memory.sv \
       rtl/program_counter.sv \
       rtl/writeback.sv \
       rtl/cpu_top.sv

TESTBENCHES := tb_alu \
               tb_register_file \
               tb_decoder \
               tb_control_unit \
               tb_immediate_generator \
               tb_memory \
               tb_cpu

TB_VVP := $(addprefix $(BUILD)/,$(addsuffix .vvp,$(TESTBENCHES)))

.PHONY: all compile test clean lint mutation programs check-programs

all: test

# The RTL on its own (cpu_top as the root) plus every testbench.
compile: $(BUILD)/cpu_top.vvp $(TB_VVP)

# iverilog does not fail on warnings, so the recipe does: any compiler output
# at all is treated as an error.
define COMPILE
@echo "IVERILOG  $@"
@$(IVERILOG) $(IFLAGS) $(1) -o $@ $(RTL) $(2) > $(BUILD)/$(3).compile.log 2>&1; status=$$?; \
  cat $(BUILD)/$(3).compile.log; \
  if [ $$status -ne 0 ]; then rm -f $@; exit 1; fi; \
  if [ -s $(BUILD)/$(3).compile.log ]; then \
    echo "error: compiler output for $(3) is treated as an error"; rm -f $@; exit 1; fi
endef

$(BUILD)/cpu_top.vvp: $(RTL) | $(BUILD)
	$(call COMPILE,-s cpu_top,,cpu_top)

$(BUILD)/%.vvp: tb/%.sv tb/tb_util.svh $(RTL) | $(BUILD)
	$(call COMPILE,,$<,$*)

$(BUILD):
	@mkdir -p $(BUILD)

test: compile
	@VVP="$(VVP)" BUILD="$(BUILD)" ./scripts/run_tests.sh $(TESTBENCHES)

clean:
	rm -rf $(BUILD)

lint:
	$(VERILATOR) --lint-only -Wall --top-module cpu_top $(RTL)

mutation:
	$(PYTHON) scripts/mutation_test.py

programs:
	$(PYTHON) scripts/asm2hex.py

check-programs:
	$(PYTHON) scripts/asm2hex.py --check
