# TinyRV32

A **single-cycle, 32-bit RISC-V CPU** written in SystemVerilog, with self-checking testbenches, test programs assembled by the GNU assembler, and a one-command simulation flow using [Icarus Verilog](https://steveicarus.github.io/iverilog/). No FPGA board is needed.

> **Scope - please read.** TinyRV32 implements a **16-instruction subset of RV32I**. It is **not** a full or compliant RV32I core, and no RISC-V compliance suite has been run against it. It has not been synthesised or put on hardware. See [Known limitations](#known-limitations) and [docs/verification.md](docs/verification.md#8-what-is-not-verified).

```
$ make test
TESTBENCH                      CHECKS  RESULT
---------                      ------  ------
tb_alu                          40078  PASS
tb_register_file                11262  PASS
tb_decoder                    1048769  PASS
tb_control_unit                   358  PASS
tb_immediate_generator          16464  PASS
tb_memory                       18196  PASS
tb_cpu                          10571  PASS

ALL 7 TESTBENCHES PASSED (1145698 checks)
```

## Project overview

TinyRV32 fetches, decodes and executes real 32-bit RISC-V machine code. Programs are written in RISC-V assembly (`programs/src/*.S`), assembled to `$readmemh` hex files, and run on the RTL in simulation. Each instruction takes exactly one clock cycle.

What is in the repository:

* 10 synthesisable SystemVerilog modules plus a shared package (`rtl/`) with clearly separated responsibilities
* 7 self-checking testbenches (`tb/`) and 15 test programs (`programs/`)
* a Makefile, a test-runner script and a GitHub Actions workflow
* architecture, ISA and verification documents (`docs/`) and a technical report ([PROJECT_REPORT.md](PROJECT_REPORT.md))

## Engineering objectives

* **Correctness first:** every instruction's semantics are defined explicitly and checked against independently derived expected values.
* **Deterministic behaviour:** defined reset, no hidden state, reproducible tests (fixed-seed random stimulus).
* **Unsupported instructions never execute silently:** anything that is not one of the 16 exact encodings traps and has no effect.
* **Modular, readable RTL:** one module per concern, shared types in one package.
* **Honest verification:** a test is reported as passing only if it ran and passed; the tests themselves are checked by injecting bugs (mutation testing).
* **Reproducible:** one command (`make test`), pinned CI image, generated hex files traceable to their assembly sources.

## CPU architecture

* Single-cycle, Harvard: separate instruction and data memories (1 KiB each by default), both starting at byte address 0.
* 32 x 32-bit register file, `x0` hard-wired to zero.
* Synchronous active-high reset; deterministic state after reset.
* Defined behaviour for every fault: the first illegal instruction, misaligned jump target, or misaligned/out-of-range load/store **halts** the CPU with no side effects and records a `trap_cause`. No CSRs or exception handlers exist.

![TinyRV32 datapath](docs/images/datapath.png)

*Full-size sources: [docs/diagrams/datapath.mmd](docs/diagrams/datapath.mmd), [docs/diagrams/control.mmd](docs/diagrams/control.mmd). More detail in [docs/architecture.md](docs/architecture.md).*

## Datapath description

In one clock cycle:

1. **Fetch** - `instruction_memory` returns the word at `pc`.
2. **Decode** - `decoder` extracts the fields and identifies the instruction; `control_unit` produces the control signals; `immediate_generator` builds the sign-extended I/S/B/J immediate; `register_file` supplies `rs1_data` and `rs2_data`.
3. **Execute** - the `alu` computes `rs1 OP (rs2 or imm)`. For loads/stores that is the address; for `BEQ`/`BNE` it is `rs1 - rs2` and the `zero` flag is the comparison.
4. **Memory** - `data_memory` is read (`LW`) or written at the clock edge (`SW`).
5. **Write-back** - `writeback` selects ALU result, memory data or `pc+4` (JAL link) and `register_file` captures it at the clock edge.
6. **Next PC** - `pc+4`, or `pc+imm` for a taken branch / JAL.

`cpu_top` allows the instruction to commit (register write, PC update) only if it raised no trap.

## Supported instruction set

| Class | Instructions |
|---|---|
| R-type | `ADD` `SUB` `AND` `OR` `XOR` `SLT` |
| I-type | `ADDI` `ANDI` `ORI` `XORI` `SLTI` |
| Load / store (word) | `LW` `SW` |
| Branch | `BEQ` `BNE` |
| Jump | `JAL` |

Everything else (shifts, `SLTU`, byte/halfword access, `BLT`/`BGE`, `JALR`, `LUI`, `AUIPC`, system instructions, M/A/F/C extensions, ...) is **not implemented** and traps as an illegal instruction. Encodings, semantics, immediate formats and the differences from the RISC-V specification are in [docs/isa-support.md](docs/isa-support.md).

## Module descriptions

| Module | File | Role |
|---|---|---|
| `cpu_top` | `rtl/cpu_top.sv` | Top level: wiring, branch decision, trap detection, commit gating |
| `program_counter` | `rtl/program_counter.sv` | PC register, `pc+4`, branch/JAL target `pc+imm` |
| `instruction_memory` | `rtl/instruction_memory.sv` | ROM loaded from a hex file; out-of-range reads return 0 (illegal) |
| `decoder` | `rtl/decoder.sv` | Field extraction and exact instruction identification |
| `control_unit` | `rtl/control_unit.sv` | Instruction -> control signals |
| `immediate_generator` | `rtl/immediate_generator.sv` | I/S/B/J immediates with sign extension |
| `register_file` | `rtl/register_file.sv` | 32 x 32 registers, 2 read ports, 1 write port, x0 = 0 |
| `alu` | `rtl/alu.sv` | ADD SUB AND OR XOR signed-SLT, `zero` flag |
| `data_memory` | `rtl/data_memory.sv` | RAM with alignment and range fault flags |
| `writeback` | `rtl/writeback.sv` | Register write-data select |
| `tinyrv32_pkg` | `rtl/tinyrv32_pkg.sv` | Opcodes and shared enumerated types |

## Repository layout

```
TinyRV32/
|-- rtl/                 synthesisable SystemVerilog
|-- tb/                  self-checking testbenches (+ tb_util.svh, data/)
|-- programs/            test programs: *.hex (generated) and src/*.S (assembly)
|-- scripts/
|   |-- run_tests.sh     runs the compiled testbenches and reports PASS/FAIL
|   |-- asm2hex.py       assembles programs/src/*.S -> programs/*.hex
|   `-- mutation_test.py bug-injection check of the testbenches
|-- docs/                architecture.md, isa-support.md, verification.md, publishing.md, diagrams/
|-- .github/workflows/ci.yml
|-- Makefile  README.md  PROJECT_REPORT.md  LICENSE  .gitignore
```

## Installation

You need **Icarus Verilog 12** (or a recent 11.x/12.x), `make` and `bash`. Nothing else is required to build and test.

```bash
# Debian / Ubuntu
sudo apt-get install iverilog make
# macOS (Homebrew)
brew install icarus-verilog
# Windows: use WSL (Ubuntu) and the Debian/Ubuntu command above
```

Check: `iverilog -V` should print version 12.0 (the version this project was tested with; other versions are untested).

Optional tools (not needed for the tests): `verilator` for `make lint`; RISC-V binutils (`binutils-riscv64-linux-gnu` on Ubuntu) for `make programs` / `make check-programs`; a waveform viewer such as GTKWave for the `.vcd` files.

## Simulation instructions

Run everything from the repository root.

```bash
make compile      # compile the RTL and all testbenches (warnings are errors)
make test         # compile, run all testbenches, print a PASS/FAIL summary
make clean        # remove build/
```

Run a single testbench, with every passing check printed, or with a waveform:

```bash
vvp -n build/tb_cpu.vvp +verbose
vvp -n build/tb_cpu.vvp +vcd        # writes build/tb_cpu.vcd
```

Optional:

```bash
make lint             # Verilator -Wall lint of the RTL
make mutation         # inject 55 bugs and confirm the tests catch them (takes a few minutes)
make programs         # regenerate programs/*.hex from programs/src/*.S
make check-programs   # fail if the committed hex files are out of date
```

### Running your own program

1. Write RV32I assembly using only the 16 supported instructions, e.g. `programs/src/hello.S`:

   ```asm
       .text
       .globl _start
   _start:
       addi x1, x0, 40
       addi x2, x0, 2
       add  x3, x1, x2        # x3 = 42
   done:
       jal  x0, done          # halt idiom: jump to self
   ```
2. `make programs` assembles every `programs/src/*.S` into `programs/<name>.hex` (needs RISC-V binutils).
3. Simulate it by instantiating the CPU with `.IMEM_INIT("programs/hello.hex")` (see `dut_init` in `tb/tb_cpu.sv`). A program ends by jumping to itself (or by trapping); the registers are visible as `dut.u_regfile.regs[i]` in a testbench or waveform.

## Test results

Captured from `make test` after `make clean` with **Icarus Verilog 12.0** on Ubuntu 24.04 (2026-12-12): all **7 testbenches pass, 1 145 698 checks, 0 failures** (table at the top of this file), in about 4 s.

| What | Result |
|---|---|
| Compile with `iverilog -g2012 -Wall` | no warnings |
| `make test` | 7 / 7 testbenches pass |
| `make lint` (Verilator 5.020 `-Wall`) | no warnings |
| `make check-programs` | 15 / 15 hex files match their assembly |
| Mutation test (55 injected bugs) | 55 killed, 0 survived |

The ALU, register file, decoder, control unit, immediate generator, memories and the complete CPU (15 programs: arithmetic, memory, branch, jump, a Fibonacci/INT_MIN program, and 10 trap cases) are all covered. Details, including exactly what each testbench checks and what is **not** verified, are in [docs/verification.md](docs/verification.md). GitHub Actions is configured but has not yet been run on GitHub by the author.

## Known limitations

* **RV32I subset only** (16 instructions) and **not compliance-tested**.
* **No sub-word memory access, shifts, `LUI`/`AUIPC`/`JALR`:** constants beyond +/-2047 must be built with adds, and there is no subroutine return or indirect jump.
* **Traps halt the CPU.** There are no CSRs, exception handlers, interrupts, or `ECALL`/`EBREAK`.
* **Not synthesised, no timing analysis, no FPGA board.** The RTL lints clean under Verilator and uses only synthesisable constructs, but no synthesis tool has been run on it. (Yosys 0.33's built-in frontend cannot parse the shared package; an `sv2v` step or a newer front end is needed.) No clock-frequency figure is claimed.
* **Small, separate memories:** 1 KiB instruction ROM and 1 KiB data RAM, both starting at address 0; no memory-mapped I/O. The memories are behavioural models and are not cleared by reset.
* **Hex files assume the default 256-word instruction memory** (they end with a pad marker at word 255).
* **Tested with one simulator** (Icarus Verilog 12.0). The testbenches use hierarchical references into the register file and memories (white-box checking), and the RTL avoids a few constructs Icarus 12 does not support.

## Future improvements

In rough priority order (none of these is started):

1. Complete RV32I: shifts, `SLTU`/`SLTIU`, `BLT`/`BGE`/`BLTU`/`BGEU`, `LB`/`LH`/`LBU`/`LHU`/`SB`/`SH`, `JALR`, `LUI`, `AUIPC`, `FENCE`.
2. Run the official RISC-V architecture tests (riscv-arch-test) once the base ISA is complete.
3. Make the RTL synthesisable by open-source tools (`sv2v` or Yosys with a newer front end), then synthesise for an FPGA and report area and timing.
4. Machine-mode traps instead of halting (CSRs, `mtvec`, `mepc`, `mcause`, `ECALL`/`EBREAK`).
5. Formal verification of the decoder and datapath (for example with `riscv-formal`).
6. A 5-stage pipeline with hazard detection and forwarding.
7. Memory-mapped UART/GPIO and a board demo.

## Documentation

* [docs/architecture.md](docs/architecture.md) - modules, control table, memory model, reset and traps
* [docs/isa-support.md](docs/isa-support.md) - instruction encodings and semantics, unsupported instructions, deviations from the RISC-V spec
* [docs/verification.md](docs/verification.md) - verification methodology, results, and what is not verified
* [docs/publishing.md](docs/publishing.md) - how to publish this project to GitHub
* [PROJECT_REPORT.md](PROJECT_REPORT.md) - technical report: design decisions, datapath, control, execution walk-through, verification, issues found

## License

MIT - see [LICENSE](LICENSE).
