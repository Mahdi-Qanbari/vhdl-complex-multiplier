TOPLEVEL_LANG = vhdl
SIM ?= ghdl

# Design under test: cmul_4m (4 multipliers), cmul_4m_nopipe (4 multipliers,
# no product register) or cmul_3m (3 multipliers).
DUT ?= cmul_3m
TOPLEVEL = $(DUT)
COCOTB_TEST_MODULES = test_cmul
VHDL_SOURCES = $(CURDIR)/rtl/cmul_pkg.vhd $(CURDIR)/rtl/cmul_4m.vhd $(CURDIR)/rtl/cmul_4m_nopipe.vhd $(CURDIR)/rtl/cmul_3m.vhd
EXTRA_ARGS += --std=08
SIM_BUILD = sim_build/$(DUT)

# Generics. Without OUT_WIDTH on the command line the RTL default is tested,
# e.g. `make OUT_WIDTH=16` reproduces the 16-bit overflow.
IN_WIDTH ?= 8
SIM_ARGS += -gG_IN_WIDTH=$(IN_WIDTH)
ifdef OUT_WIDTH
SIM_ARGS += -gG_OUT_WIDTH=$(OUT_WIDTH)
endif
export DUT
export PYTHONPATH := $(CURDIR)/tests:$(PYTHONPATH)
export COCOTB_ANSI_OUTPUT = 0

include $(shell cocotb-config --makefiles)/Makefile.sim

# Run the tests on all designs.
.PHONY: all-duts
all-duts:
	$(MAKE) --no-print-directory DUT=cmul_4m
	$(MAKE) --no-print-directory DUT=cmul_4m_nopipe
	$(MAKE) --no-print-directory DUT=cmul_3m

# Reproduce the overflow: with 16-bit outputs both designs must FAIL, and fail
# for the right reason (the -128 overflow). The log is kept as evidence.
.PHONY: bug
bug:
	@mkdir -p docs
	@rm -f docs/overflow_failure.log
	@for dut in cmul_4m cmul_3m; do \
	  echo "===== $$dut, OUT_WIDTH=16 =====" >> docs/overflow_failure.log; \
	  if $(MAKE) --no-print-directory -s DUT=$$dut OUT_WIDTH=16 > docs/run.log 2>&1; then \
	    echo "ERROR: $$dut with 16-bit outputs passed; the overflow test should fail"; exit 1; \
	  fi; \
	  grep -E "ERROR +cocotb\.|\*\* (test_cmul|TESTS=)" docs/run.log \
	    | sed -E -e "s/^ *//" -e "s/^\*\* (test_cmul\.[a-z_]+) +(PASS|FAIL).*/\1  \2/" \
	             -e "s/^\*\* (TESTS=[^ ]+ PASS=[^ ]+ FAIL=[^ ]+ SKIP=[^ ]+).*/\1/" \
	    >> docs/overflow_failure.log; \
	  grep -q "overflows signed 16-bit" docs/run.log \
	    || { echo "ERROR: $$dut failed, but not because of the overflow"; exit 1; }; \
	done; rm -f docs/run.log
	@echo "OK: both designs fail at 16 bits because of the -128 overflow"
	@cat docs/overflow_failure.log
