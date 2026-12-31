TBS := \
	lvt_memory_tb \
	lvt_memory_pipelined_tb \
	lvt_asymmetric_memory_tb \
	simple_dual_port_memory_wrapper_tb \
	xor_memory_tb \
	xor_distributed_memory_tb \
	xor_bram_memory_pipelined_tb \
	xor_distributed_memory_pipelined_tb \
	xor_asymmetric_memory_tb \
	random_traffic_tb \
	banked_memory_tb \
	multi_pumped_memory_tb

SYN_TOPS := \
	lvt_memory_syn \
	lvt_memory_syn_pipelined \
	register_memory \
	xor_bram_memory_pipelined_syn \
	xor_distributed_memory_syn

YOSYS_TOPS := \
	xor_memory \
	xor_bram_memory_pipelined \
	xor_distributed_memory \
	xor_distributed_memory_pipelined \
	lvt_memory \
	lvt_memory_pipelined \
	lvt_asymmetric_memory \
	xor_asymmetric_memory \
	banked_memory \
	multi_pumped_memory

RTL_SRCS := $(wildcard rtl/*.sv rtl/banked/*.sv)
PYTEST ?= $(if $(wildcard .venv/bin/pytest),.venv/bin/pytest,pytest)
VIVADO ?= $(if $(XILINX_VIVADO),$(XILINX_VIVADO)/bin/vivado,vivado)
XVLOG ?= $(VIVADO:%vivado=%xvlog)
XELAB ?= $(VIVADO:%vivado=%xelab)
XSIM ?= $(VIVADO:%vivado=%xsim)
VERIBLE_LINT ?= verible-verilog-lint
VERIBLE_FMT ?= verible-verilog-format
SV2V ?= sv2v
YOSYS ?= yosys

SYNTH_TOP ?= xor_bram_memory_pipelined
SYNTH_PART ?= xcvu47p-fsvh2892-3-e
SYNTH_WIDTH ?= 32
SYNTH_DEPTH ?= 1024
# A number of ports or, for asymmetric memories, a mix of full, write-only and read-only ports.
SYNTH_PORTS ?= $(if $(findstring asymmetric,$(SYNTH_TOP)),2f2w2r,4)
SYNTH_CLK_NS ?= 2.5
USE_XPM ?= 0
SYNTH_OUT_DIR ?= syn/out/$(SYNTH_TOP)_$(SYNTH_PORTS)p_xpm$(USE_XPM)

# The testbenches run for about a second, so skipping C++ optimization makes `make sim` faster overall.
VERILATOR_FLAGS := -Wall -y rtl -y rtl/banked -y tb -MAKEFLAGS OPT_FAST=-O0
# Traced builds get their own directory, so that changing TRACE never reuses the wrong build.
SIM_DIR := build
ifeq ($(TRACE),1)
VERILATOR_FLAGS += --trace-fst +define+TRACE
SIM_DIR := build/trace
endif

RUN_TARGETS := $(addprefix run_,$(TBS))

.PHONY: sim sim_xpm lvt_sim lvt_pipelined_sim simple_dual_port_memory_wrapper_sim test lint_syn lint_style synth_yosys synth clean $(RUN_TARGETS)

sim: $(RUN_TARGETS)

lvt_sim: run_lvt_memory_tb

lvt_pipelined_sim: run_lvt_memory_pipelined_tb

simple_dual_port_memory_wrapper_sim: run_simple_dual_port_memory_wrapper_tb

define TB_RULES
$(SIM_DIR)/$(1)/V$(1): tb/$(1).sv $$(RTL_SRCS) makefile
	mkdir -p $(SIM_DIR)/$(1)
	verilator $$(VERILATOR_FLAGS) --binary --Mdir $(SIM_DIR)/$(1) --top-module $(1) $$<

run_$(1): $(SIM_DIR)/$(1)/V$(1)
	$$<
endef

$(foreach tb,$(TBS),$(eval $(call TB_RULES,$(tb))))

$(SIM_DIR)/random_traffic_tb/Vrandom_traffic_tb: tb/traffic_checker.sv
$(SIM_DIR)/banked_memory_tb/Vbanked_memory_tb: tb/banked_traffic_checker.sv

# Tests every memory in Vivado's simulator, with USE_XPM=1 where it is an option, because Verilator has no
# XPM library. The simulator exits with 0 even when a test fails, so the last command checks its log.
sim_xpm:
	mkdir -p build/sim_xpm
	cd build/sim_xpm && \
	$(XVLOG) -sv -L xpm $(abspath $(RTL_SRCS) tb/traffic_checker.sv tb/random_traffic_tb.sv) && \
	$(XELAB) -L xpm --generic_top USE_XPM=1 -s random_traffic random_traffic_tb && \
	$(XSIM) random_traffic -R && \
	grep -qx Passed xsim.log

test:
	$(PYTEST) -v tb/test_runner.py

lint_syn:
	@for top in $(SYN_TOPS); do \
		verilator -Wall -y rtl --lint-only --top-module $$top syn/$$top.sv || exit 1; \
	done

lint_style:
	$(VERIBLE_LINT) --rules_config=.rules.verible_lint $(RTL_SRCS) syn/*.sv
	$(VERIBLE_FMT) --flagfile=.verible_format --verify --inplace $(RTL_SRCS) syn/*.sv

synth_yosys:
	mkdir -p build
	$(SV2V) -DSYNTHESIS $$(cat rtl/mpm.f) > build/mpm_v2k.v
	@for top in $(YOSYS_TOPS); do \
		echo "=== Yosys synth_xilinx: $$top ==="; \
		$(YOSYS) -q -p "read_verilog build/mpm_v2k.v; hierarchy -check -top $$top; proc; synth_xilinx -top $$top; select -assert-none t:\$$dlatch*" || exit 1; \
	done

synth:
	$(VIVADO) -mode batch -nojournal -nolog -source syn/synth.tcl -tclargs $(SYNTH_TOP) $(SYNTH_PART) $(SYNTH_WIDTH) $(SYNTH_DEPTH) $(SYNTH_PORTS) $(SYNTH_CLK_NS) $(SYNTH_OUT_DIR) $(USE_XPM)

clean:
	rm -rf obj_dir build
