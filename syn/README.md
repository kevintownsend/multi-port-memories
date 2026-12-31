# Synthesis Workflows (`syn/`)

This directory provides reproducible out-of-context (OOC) Vivado synthesis via a scripted non-project Tcl flow and serialized I/O wrappers for high-port-count designs.

## Non-Project Vivado OOC Flow (`synth.tcl`)

[`synth.tcl`](synth.tcl) elaborates and synthesizes any RTL module or synthesis wrapper from [`../rtl/mpm.f`](../rtl/mpm.f) in memory, applies an OOC clock constraint on `clk` (and on the faster `clk_mem` of `multi_pumped_memory`), and emits utilization and timing reports.

### Direct Vivado Batch Usage

```sh
vivado -mode batch -nojournal -nolog -source syn/synth.tcl \
  -tclargs <top> <part> <width> <depth> <ports> <clk_ns> <out_dir> [use_xpm] [run_impl]
```

Default `-tclargs` values:

| Arg | Name | Default | Notes |
| --- | --- | --- | --- |
| `0` | `top` | `xor_bram_memory_pipelined` | Any module in `rtl/` or wrapper in `syn/<top>.sv` |
| `1` | `part` | `xcvu47p-fsvh2892-3-e` | Paper's VU47P-3 target; falls back to `xc7a200tiffg1156-1L` if unavailable locally |
| `2` | `width` | `32` | Word width (`WIDTH`) |
| `3` | `depth` | `1024` | Word depth (`DEPTH`) |
| `4` | `ports` | `4`, or `2f2w2r` for asymmetric modules | Port count (`PORTS`), or for asymmetric modules a mix such as `2f2w2r`: 2 full, 2 write-only, and 2 read-only ports |
| `5` | `clk_ns` | `2.5` | Target clock period of `clk` in ns for `create_clock`. `clk_mem` gets that period divided by 2 for 4 ports, by 3 for 6, and so on. |
| `6` | `out_dir` | `syn/out/${top}_${ports}p` | Output report directory |
| `7` | `use_xpm` | `0` (or `$MPM_USE_XPM`) | Passed as `-generic USE_XPM=...` on XPM-enabled XOR modules |
| `8` | `run_impl` | `0` (or `$MPM_RUN_IMPL`) | Set to `1` to also run `opt_design`, `place_design`, and `route_design` |

### `make synth` Wrapper

The root [`makefile`](../makefile) exposes the same parameters as overridable Make variables:

```sh
# Portable BRAM inference (USE_XPM=0)
make synth SYNTH_TOP=xor_bram_memory_pipelined SYNTH_PORTS=8 SYNTH_WIDTH=32 SYNTH_DEPTH=1024 USE_XPM=0

# Native Xilinx xpm_memory_sdpram BRAM primitive (USE_XPM=1)
make synth SYNTH_TOP=xor_bram_memory_pipelined SYNTH_PORTS=8 SYNTH_WIDTH=32 SYNTH_DEPTH=1024 USE_XPM=1

# High-port serialized wrapper example
make synth SYNTH_TOP=xor_bram_memory_pipelined_syn SYNTH_PORTS=16 SYNTH_WIDTH=32 SYNTH_DEPTH=1024

# Asymmetric memory with 4 full, 2 write-only, and 2 read-only ports
make synth SYNTH_TOP=xor_asymmetric_memory SYNTH_PORTS=4f2w2r

# LUT RAM XOR memory and the same memory in registers, after place and route
MPM_RUN_IMPL=1 make synth SYNTH_TOP=xor_distributed_memory SYNTH_PORTS=2 SYNTH_DEPTH=32 SYNTH_PART=xcku3p-ffva676-3-e
MPM_RUN_IMPL=1 make synth SYNTH_TOP=register_memory SYNTH_PORTS=2 SYNTH_DEPTH=32 SYNTH_PART=xcku3p-ffva676-3-e
```

Variables supported by `make synth`: `SYNTH_TOP`, `SYNTH_PART`, `SYNTH_WIDTH`, `SYNTH_DEPTH`, `SYNTH_PORTS`, `SYNTH_CLK_NS`, `USE_XPM`, and `SYNTH_OUT_DIR`.

### Output Reports

Each run creates three files under `SYNTH_OUT_DIR`:

- `utilization.rpt`: Full hierarchical and primitive resource report (`report_utilization`).
- `timing_summary.rpt`: Setup timing summary (`report_timing_summary -delay_type max -max_paths 5`).
- `summary.txt`: Compact key-value summary of `top`, `part`, `width`, `depth`, `ports`, `use_xpm`, `clk_ns`, `wns_ns`, `min_period_ns`, and computed `fmax_mhz`.

`fmax_mhz` is the highest clock rate that meets both the setup paths (`wns_ns`) and the minimum clock period of the RAMs (`min_period_ns`). For `multi_pumped_memory`, it is the rate of `clk`, and everything that has to be as fast as `clk_mem` counts with its share of a `clk` cycle. It covers paths between registers and RAMs inside the module, not paths from its inputs or to its outputs. Unless `run_impl` is set, it is an estimate from before place and route.

## Serialized I/O Wrappers (`*_syn.sv`)

Multi-port designs with `PORTS >= 16` exceed physical FPGA I/O pin counts if synthesized with raw parallel ports. The wrappers below pack inputs and outputs into narrow shift-register chains (`d`, `push`, `q`) so OOC synthesis preserves internal memory structure without I/O bottlenecks:

- [`lvt_memory_syn.sv`](lvt_memory_syn.sv): Wraps `lvt_memory`
- [`lvt_memory_syn_pipelined.sv`](lvt_memory_syn_pipelined.sv): Wraps `lvt_memory_pipelined`
- [`xor_bram_memory_pipelined_syn.sv`](xor_bram_memory_pipelined_syn.sv): Wraps `xor_bram_memory_pipelined` (exposes `USE_XPM`)
- [`xor_distributed_memory_syn.sv`](xor_distributed_memory_syn.sv): Wraps `xor_distributed_memory`

## Register Baseline (`register_memory.sv`)

[`register_memory.sv`](register_memory.sv) is the same memory as `xor_distributed_memory`, built from registers and multiplexers. It is only here to [compare the XOR memory with](../README.md#xor-in-lut-ram), so it is not part of the library in `rtl/`.
