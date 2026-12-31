# Multi-Port Memories for FPGAs

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)

Parameterized multi-port memories in SystemVerilog for FPGA block RAM (BRAM) and LUT RAM, built in four ways: XOR, live value tables (LVT), multi-pumping, and banking.

New to these methods? The [interactive guide](https://krtownsend.com/multi-port-memories/) steps through each one and compares what they cost.

> **Relationship to the FPGA '26 paper:** This repository (formerly `xor-lvt-mpm`) continues the code from [`mpm`](https://github.com/kevintownsend/mpm), the repository cited by the paper below. `mpm` stays as the paper's companion, with the code as published under its [`fpga26`](https://github.com/kevintownsend/mpm/tree/fpga26) tag. Development happens here, so this code is not tied to reproducing the paper's exact implementation.

## Scope

This repository aims to be the one place to start with multi-port memories for FPGAs. It has one good design for each main method, not every variation.

| Method | Main design | Variations here today |
| --- | --- | --- |
| XOR | [`xor_asymmetric_memory`](rtl/xor_asymmetric_memory.sv) | `xor_memory` and `xor_bram_memory_pipelined` (wrappers) |
| XOR in LUT RAM | [`xor_distributed_memory`](rtl/xor_distributed_memory.sv) | `xor_distributed_memory_pipelined` (wrapper) |
| Live value table (LVT) | [`lvt_asymmetric_memory`](rtl/lvt_asymmetric_memory.sv) | `lvt_memory` and `lvt_memory_pipelined` (wrappers) |
| Banking | [`banked_memory`](rtl/banked/banked_memory.sv), a crossbar with dual-port banks | None |
| Multi-pumping | [`multi_pumped_memory`](rtl/multi_pumped_memory.sv), one dual-port memory on a faster clock | None |

The wrappers only set parameters of the main design: which ports it has, and whether it is pipelined. They add no second copy of the logic.

### What gets added

A new design has to meet all three of these:

1. **It offers a better trade-off.** For a realistic mix of ports, measurements show that no design here matches it on BRAMs, LUTs, clock speed, latency, and waiting all at once.
2. **It is more than a variation.** If it differs from a design here by one choice, such as an extra pipeline stage, it becomes a parameter of that design.
3. **It is tested like the rest.** It has a self-checking testbench, passes the lint and synthesis checks in CI, and documents what happens when two ports use the same address.

Combinations, such as an LVT with multi-pumped BRAMs, are explained but not built. The [guide](https://krtownsend.com/multi-port-memories/) shows how the methods work and what they cost. Its pages are in [`site/`](site/).

### Two kinds of memory

- **Every port, every cycle:** XOR, LVT, and multi-pumping. No port ever waits, and reads take a fixed number of cycles.
- **Ports may wait:** banking. Ports need a handshake, reads take a varying number of cycles, and a write may not be visible to other ports right away.

One cannot simply replace the other, so banking has its own folder, tests, and [README section](#banked-memory).

### What lives elsewhere

- [`banked-mpm`](https://github.com/kevintownsend/banked-mpm): the project that `banked_memory` comes from, with the other banked designs, including the omega networks for 16 ports or more, and experiments.
- [`mpm`](https://github.com/kevintownsend/mpm): the companion to the FPGA '26 paper, with the code as published.

## Background & Synthesis Results

The architectures were introduced in:

> **Multi-Port Memory with Bidirectional Ports for FPGAs Using XOR and LVT Methods**  
> Kevin Townsend — *Proceedings of the 2026 ACM/SIGDA International Symposium on Field Programmable Gate Arrays (FPGA '26)*  
> DOI: [10.1145/3748173.3779548](https://doi.org/10.1145/3748173.3779548) · [Short Paper (PDF)](https://github.com/kevintownsend/mpm/blob/v1.0.0/doc/fpga26/paper.pdf) · [Poster (PDF)](https://github.com/kevintownsend/mpm/blob/v1.0.0/doc/fpga26/poster/poster.pdf) · [Full Manuscript (PDF)](https://github.com/kevintownsend/mpm/blob/v1.0.0/doc/paper.pdf)

- **Key Idea**: Generalizes XOR multi-port memory ($a \oplus b \oplus b = a$) to support bidirectional (read/write) ports using $F^2$ simple dual-port RAMs, and uses bidirectional XOR memory as the Live Value Table (LVT) index to scale wide multi-port memories with $F(F - 1)/2$ data BRAMs.

![Generalized bidirectional multi-port XOR memory architecture with 2 full ports, 2 write-only ports, and 2 read-only ports](doc/xor_architecture.png)

*Generalized XOR memory architecture (`2` full, `2` write-only, and `2` read-only ports using `22` RAMs). The repository provides symmetric bidirectional modules (`FULL PORTS = PORTS`, using `PORTS²` RAMs for XOR and `PORTS*(PORTS-1)/2` data BRAMs for LVT) alongside the generalized asymmetric [`xor_asymmetric_memory`](rtl/xor_asymmetric_memory.sv) and [`lvt_asymmetric_memory`](rtl/lvt_asymmetric_memory.sv) modules supporting any mix of `(FULL_PORTS, WRITE_PORTS, READ_PORTS)`. With `F` full, `W` write-only, and `R` read-only ports, the LVT version uses `F(F - 1)/2 + FW + R(F + W)` data BRAMs: `13` for the configuration shown.*

- **Vivado Synthesis Summary from the Manuscript** (`WIDTH = 32`, `DEPTH = 1024`, targeting an AMD Virtex UltraScale+ HBM VU47P-3; 16- and 32-port designs wrapped with serialized I/O in [`syn/`](syn/)):

| Ports | XOR BRAM (`Fmax` / BRAMs / LUTs) | LVT (`Fmax` / BRAMs / LUTs) | LVT Pipelined (`Fmax` / BRAMs / LUTs) |
| --- | --- | --- | --- |
| 2 | 625 MHz / 4 / 144 | 588 MHz / 1 / 191 | 714 MHz / 1 / 119 |
| 4 | 476 MHz / 16 / 512 | 556 MHz / 6 / 1,144 | 667 MHz / 6 / 1,268 |
| 8 | 370 MHz / 64 / 1,920 | 455 MHz / 28 / 5,428 | 625 MHz / 28 / 5,588 |
| 16 | 263 MHz / 256 / 6,656 | 250 MHz / 120 / 31,075 | 417 MHz / 120 / 31,328 |
| 32 | 123 MHz / 1,024 / 10,240 | 127 MHz / 496 / 161,216 | 247 MHz / 496 / 162,960 |

*These figures are copied from the manuscript. The current RTL includes later fixes to the memories and the synthesis wrappers. At 2, 4, and 8 ports, it uses the same number of BRAMs and within 12% of the LUTs in Vivado 2026.2, except that the 2-port LVTs now reduce to one BRAM and no LUTs. `Fmax` and the 16- and 32-port designs have not been re-measured.*

## Modules

All symmetric multi-port modules, except for `banked_memory`, share a uniform port interface:

- `clk`: Clock input
- `addr[PORTS-1:0]`: Per-port read/write address (`$clog2(DEPTH)` bits)
- `d[PORTS-1:0]`: Per-port write data (`WIDTH` bits)
- `en[PORTS-1:0]`: Per-port write enable
- `q[PORTS-1:0]`: Per-port read data (`WIDTH` bits)

`multi_pumped_memory` also has a second, faster clock, [`clk_mem`](#multi-pumped-memory).

They are parameterized by `WIDTH`, `DEPTH`, and `PORTS` (`PORTS >= 2`, or `PORTS >= 3` for `multi_pumped_memory`). Defaults are 8 ports or fewer so that tool runs stay short; larger port counts can take synthesis tools much longer.

`xor_asymmetric_memory` and `lvt_asymmetric_memory` replace `PORTS` with `FULL_PORTS`, `WRITE_PORTS`, and `READ_PORTS`, and have separate `full_*`, `write_*`, and `read_*` ports. Any of the three can be 0, as long as at least two ports can write and at least one can read. For a count of 0, SystemVerilog still makes a port array of two unused elements, `[-1:0]`; [`xor_memory`](rtl/xor_memory.sv) shows how to connect them.

The three main XOR and LVT designs also have a `PIPELINED` parameter, which is off by default. It adds registers for higher clock speeds, and read data then comes out after 2 cycles. The `*_pipelined` modules are wrappers that set it, with only full ports.

| Module | Backing Storage | Read Latency | Notes |
| --- | --- | --- | --- |
| [`xor_memory`](rtl/xor_memory.sv) | `xor_asymmetric_memory` | 1 cycle | Wrapper for `xor_asymmetric_memory` with only full ports (`PORTS²` RAMs) |
| [`xor_asymmetric_memory`](rtl/xor_asymmetric_memory.sv) | `simple_dual_port_memory_wrapper` (`USE_XPM=0`) or `simple_dual_port_memory_xilinx` (`USE_XPM=1`) | 1 cycle | Any mix of `FULL_PORTS`, `WRITE_PORTS`, and `READ_PORTS` (`(W + F)(W + F + R) - W` RAMs); buffered write with same-cycle write forwarding |
| [`xor_bram_memory_pipelined`](rtl/xor_bram_memory_pipelined.sv) | `xor_asymmetric_memory` | 2 cycles | Wrapper for `xor_asymmetric_memory` with only full ports and `PIPELINED=1`, which registers the outputs |
| [`xor_distributed_memory`](rtl/xor_distributed_memory.sv) | `simple_distributed_ram` | 0 cycles (comb.) | Synchronous write, combinational read |
| [`xor_distributed_memory_pipelined`](rtl/xor_distributed_memory_pipelined.sv) | `xor_distributed_memory` | 2 cycles | Wrapper for `xor_distributed_memory` with `PIPELINED=1`; [writes take an extra cycle](#read-and-write-rules) |
| [`lvt_memory`](rtl/lvt_memory.sv) | `lvt_asymmetric_memory` | 1 cycle | Wrapper for `lvt_asymmetric_memory` with only full ports (`PORTS*(PORTS-1)/2` data BRAMs) |
| [`lvt_asymmetric_memory`](rtl/lvt_asymmetric_memory.sv) | `dual_port_memory` + `simple_dual_port_memory`, XOR-based LVT in `simple_distributed_ram` | 1 cycle | Same ports as `xor_asymmetric_memory` with fewer BRAMs (`F(F - 1)/2 + FW + R(F + W)`) but more LUTs for the LVT |
| [`lvt_memory_pipelined`](rtl/lvt_memory_pipelined.sv) | `lvt_asymmetric_memory` | 2 cycles | Wrapper for `lvt_asymmetric_memory` with only full ports and `PIPELINED=1`; [writes take an extra cycle](#read-and-write-rules) |
| [`multi_pumped_memory`](rtl/multi_pumped_memory.sv) | One `dual_port_memory` | 3 cycles | Stores the data only once, but [needs a memory clock](#multi-pumped-memory) that is `PORTS / 2` times as fast as `clk` |

### Read and Write Rules

- A read returns the value from before any write in the same cycle.
- Two ports must not write the same address in the same cycle. An XOR memory then stores a mix of the old and new values, an LVT memory can return different values on different ports, and the block RAM in a multi-pumped memory can store anything. The next write to that address repairs it.
- With `PIPELINED=1`, `xor_distributed_memory` and `lvt_asymmetric_memory` take an extra cycle to write, and so do their wrappers `xor_distributed_memory_pipelined` and `lvt_memory_pipelined`. In the cycle after a write, reading the same address can still return the old value, and a *different* port must not write the same address. Doing so corrupts that address until the next write to it.

### XOR in LUT RAM

[`xor_distributed_memory`](rtl/xor_distributed_memory.sv) suits small memories, and memories that have to return read data in the same cycle, which block RAM cannot do. LUT RAM has only one write port, so the usual way to get a second one is to build the memory from registers and multiplexers. The XOR memory takes far less area:

| 2 full ports | LUTs | Registers |
| --- | --- | --- |
| **32 bits × 32** | | |
| `xor_distributed_memory` | 136 | 0 |
| Registers | 1,604 | 1,024 |
| **32 bits × 64** | | |
| `xor_distributed_memory` | 208 | 0 |
| Registers | 2,335 | 2,048 |

*Vivado 2026.2 on a Kintex UltraScale+ KU3P-3, after place and route (`make synth` with `MPM_RUN_IMPL=1`). The register version is [`syn/register_memory.sv`](syn/register_memory.sv). Clock speed is left out because reads are combinational, so it depends on the logic around the memory.*

### Multi-Pumped Memory

[`multi_pumped_memory`](rtl/multi_pumped_memory.sv) stores the data only once, in one dual-port memory that runs on a faster clock, `clk_mem`. In every cycle of `clk`, its two sides take turns: they first serve ports 0 and 1, then ports 2 and 3, and so on. From the outside it works like the memories above, with the same [read and write rules](#read-and-write-rules).

It needs the fewest BRAMs and LUTs, but the logic around it can run at only a fraction of the BRAM's top speed:

| 32 bits × 1024 | BRAMs | LUTs | `Fmax` of `clk` | Read latency |
| --- | --- | --- | --- | --- |
| **4 full ports** | | | | |
| `multi_pumped_memory` | 1 | 148 | 359 MHz | 3 cycles |
| `lvt_memory_pipelined` | 6 | 1,211 | 718 MHz | 2 cycles |
| `xor_bram_memory_pipelined` | 16 | 575 | 459 MHz | 2 cycles |
| **8 full ports** | | | | |
| `multi_pumped_memory` | 1 | 520 | 180 MHz | 3 cycles |
| `lvt_memory_pipelined` | 28 | 5,558 | 718 MHz | 2 cycles |
| `xor_bram_memory_pipelined` | 64 | 2,048 | 383 MHz | 2 cycles |

*Vivado 2026.2 on a Kintex UltraScale+ KU3P-3, after place and route (`make synth` with `MPM_RUN_IMPL=1`). 718 MHz is the limit of the BRAMs, and the multi-pumped memories reach exactly a half and a quarter of it. These runs assume ideal clocks. In complete designs with an MMCM and clock buffers, both multi-pumped sizes met timing with `clk_mem` at 712.5 MHz.*

- **Clocks:** `clk_mem` has to run exactly 2 times as fast as `clk` for 3 or 4 ports, 3 times for 5 or 6, and 4 times for 7 or 8. Their rising edges have to line up, so make both clocks with the same clock generator. On UltraScale+, for example, let one MMCM output drive `clk_mem` through a `BUFGCE` and `clk` through a `BUFGCE_DIV`. The paths between the clocks need no constraints of their own, and must not be excluded from timing analysis.
- **Timing around it:** all inputs and outputs go straight to registers on `clk`, so the logic around the memory has a full cycle of `clk`.
- **Starting up:** there is no reset. Both clocks have to run for one cycle of `clk` before the first request.
- **Write-only and read-only ports:** leave `q` unconnected, or set `en` to 0. They cost about as much as full ports, because the block RAM has two full ports anyway.
- **Simulation:** both clocks have to rise in the same simulation step. Dividing `clk_mem` with a nonblocking assignment (`clk <= !clk`) makes `clk` rise a step later. Set both from one process with `=` instead. The memory stops the simulation with an error if the clocks do not fit together.

### Banked Memory

[`banked_memory`](rtl/banked/banked_memory.sv) stores the data only once, in `PORTS / 2` dual-port banks. The low address bits choose the bank, and a crossbar connects every port to every bank. When several ports want the same bank, their requests wait in queues.

It needs far fewer BRAMs than the other memories, but ports have to wait now and then:

| 8 full ports, 32 bits × 1024 | BRAMs | LUTs | `Fmax` | Read latency | Random reads accepted |
| --- | --- | --- | --- | --- | --- |
| `banked_memory` | 4 | 4,004 | 718 MHz | 13 cycles or more | 94% |
| `lvt_memory_pipelined` | 28 | 5,558 | 718 MHz | 2 cycles | 100% |
| `xor_bram_memory_pipelined` | 64 | 2,048 | 383 MHz | 2 cycles | 100% |

*Vivado 2026.2 on a Kintex UltraScale+ KU3P-3, after place and route (`make synth` with `MPM_RUN_IMPL=1`). 718 MHz is the limit of the BRAMs. The last column is simulated, with every port trying to read a random address in every cycle.*

- **More or fewer ports:** with random reads, ports can send in 97% of the cycles with 4 ports, and in 92% with 16. The crossbar grows with the square of the number of ports.
- **More reads in flight:** `REORDER_DEPTH=64` raises the 94% to 98%, for about 5% more LUTs.
- **Worst case:** if every port keeps using the same bank, the whole memory handles only 2 requests per cycle. Address patterns that step by a multiple of `PORTS / 2` do this.

| Port | Meaning |
| --- | --- |
| `addr`, `d`, `rd_en`, `wr_en` | Request of each port: a read, a write, or nothing. A port cannot read and write in the same cycle. |
| `full` | The port must not send a request in this cycle. |
| `valid`, `q` | Read data, for one cycle. Each port gets it in the order in which it sent its reads. |
| `stall` | Holds read data back: `valid` stays low in the cycle after `stall` is high. |
| `rst` | One cycle is enough. All `full` signals then stay high for about `2 * REORDER_DEPTH` cycles while the queues start up. FPGAs also do this when they power up. The reset drops requests that are still waiting but does not clear the memory. |

| Parameter | Default | Values |
| --- | --- | --- |
| `WIDTH` | 32 | Any |
| `DEPTH` | 1024 | Power of 2, at least `2 * PORTS` |
| `PORTS` | 8 | Power of 2, at least 4 |
| `REORDER_DEPTH` | 32 | Reads in flight per port: power of 2, at least 4 |
| `FIFO_DEPTH` | 32 | Length of the queues in the crossbars: power of 2, at least 8 |

**When two ports use the same address:**

- A port always sees its own writes: a read returns the last value the port wrote before it, or something newer.
- Another port can still read the old value many cycles after a write, because the write may be waiting in a queue. There is no fixed limit.
- To be sure that a write has arrived, read it back on the port that wrote it. Once `valid` returns the new value, every read that any port sends from then on sees it too.
- Two ports must not write the same address unless the first write has been read back before the second is sent, even if the writes are many cycles apart. They can otherwise arrive in either order. If they arrive in the same cycle, the stored value is undefined, and simulations stop with an error.

### Supporting Primitives & Synthesis Wrappers

- [`rtl/simple_dual_port_memory.sv`](rtl/simple_dual_port_memory.sv): Generic synchronous simple dual-port RAM.
- [`rtl/simple_dual_port_memory_wrapper.sv`](rtl/simple_dual_port_memory_wrapper.sv): Adds read-during-write bypass forwarding around `simple_dual_port_memory`.
- [`rtl/simple_dual_port_memory_xilinx.sv`](rtl/simple_dual_port_memory_xilinx.sv): Xilinx `xpm_memory_sdpram` wrapper selected via `USE_XPM=1` on BRAM XOR modules for Vivado flows.
- [`rtl/simple_distributed_ram.sv`](rtl/simple_distributed_ram.sv): Synchronous write / combinational read distributed RAM primitive.
- [`rtl/dual_port_memory.sv`](rtl/dual_port_memory.sv): True dual-port RAM primitive for LVT data banks, `multi_pumped_memory`, and the banks of `banked_memory`.
- [`syn/`](syn/): Scripted non-project Vivado flow ([`syn/synth.tcl`](syn/synth.tcl)), serialized shift-register I/O wrappers (`*_syn.sv`), and synthesis documentation ([`syn/README.md`](syn/README.md)).

## Simulation & Linting

Install Verilator:

```sh
sudo apt install verilator
```

Run all SystemVerilog testbenches in parallel (compiled with `verilator -Wall --binary`):

```sh
make -j sim
```

Two of them send random traffic to every port. `random_traffic_tb` checks each read against a reference model, and `banked_memory_tb` checks the ordering rules of `banked_memory` and how often its ports have to wait. `multi_pumped_memory_tb` checks what comes from having two clocks, such as starting up.

To emit compressed FST waveforms under `build/` for debugging, from all testbenches or just one:

```sh
make -j TRACE=1 sim
make TRACE=1 run_xor_memory_tb
```

Verilator has no copy of AMD's XPM library, so `USE_XPM=1` is tested in Vivado's simulator instead. This runs `random_traffic_tb`, which covers every memory except `banked_memory`, using XPM where it is an option (set `VIVADO` to the path of `vivado` if it is not on your `PATH`):

```sh
make sim_xpm
```

Run the parameterized `cocotb` + `pytest` randomized verification matrix across the 6 symmetric XOR and LVT modules and `PORTS = 2, 3, 4, 5, 8` (requires `cocotb` and `pytest` in `.venv/` or on `PATH`):

```sh
make test
```

Lint all synthesis wrappers in `syn/` with Verilator:

```sh
make lint_syn
```

Run Verible style lint and formatting verification (`.rules.verible_lint` and `.verible_format`):

```sh
make lint_style
```

Individual SystemVerilog targets are also available (`make lvt_sim`, `make lvt_pipelined_sim`, `make simple_dual_port_memory_wrapper_sim`), and build artifacts can be removed with:

```sh
make clean
```

## Synthesis & IP Packaging

### Open-Source Synthesis (`sv2v` + `yosys`)

Convert SystemVerilog sources in [`rtl/mpm.f`](rtl/mpm.f) to Verilog-2005 with `sv2v` and run Yosys `synth_xilinx` with latch checks across all 10 top-level RTL modules:

```sh
make synth_yosys
```

### Scripted Vivado Non-Project Synthesis

Run reproducible out-of-context (OOC) Vivado synthesis via [`syn/synth.tcl`](syn/synth.tcl):

```sh
make synth SYNTH_TOP=xor_bram_memory_pipelined SYNTH_PORTS=8 SYNTH_WIDTH=32 SYNTH_DEPTH=1024 USE_XPM=0
make synth SYNTH_TOP=xor_bram_memory_pipelined SYNTH_PORTS=8 SYNTH_WIDTH=32 SYNTH_DEPTH=1024 USE_XPM=1
make synth SYNTH_TOP=xor_asymmetric_memory SYNTH_PORTS=2f2w2r  # 2 full, 2 write-only, 2 read-only ports
```

By default, [`syn/synth.tcl`](syn/synth.tcl) targets `xcvu47p-fsvh2892-3-e` (the paper's VU47P-3 benchmark part) and automatically falls back to `xc7a200tiffg1156-1L` if UltraScale+ parts are not installed locally. See [`syn/README.md`](syn/README.md) for all CLI arguments, wrapper details, and output reports (`utilization.rpt`, `timing_summary.rpt`, `summary.txt`).

### FuseSoC IP Core ([`multi-port-memories.core`](multi-port-memories.core))

Register the local library and run Verilator lint, simulation, or Vivado/Yosys synthesis via FuseSoC:

```sh
fusesoc library add multi-port-memories .
fusesoc run --target=lint multi-port-memories
fusesoc run --target=sim multi-port-memories
fusesoc run --target=synth multi-port-memories        # Vivado
fusesoc run --target=synth_yosys multi-port-memories  # sv2v + Yosys
```

## Citing

If you use this code in research, please cite the FPGA '26 paper. GitHub's **Cite this repository** button uses [`CITATION.cff`](CITATION.cff).

## Contributing

To contribute, please file an issue or open a pull request on GitHub:

```sh
git clone https://github.com/kevintownsend/multi-port-memories.git
```
