# Verification

This document says what is verified, how, and - just as important - what is **not**.
All numbers below were produced by running the commands shown, on **Icarus Verilog 12.0 (stable)**, Ubuntu 24.04, 2026-12-12. Nothing here is an estimate.

## 1. How to run

```bash
make test                          # compile everything, run all 7 testbenches
vvp -n build/tb_cpu.vvp +verbose   # one testbench, print every passing check too
vvp -n build/tb_cpu.vvp +vcd       # also write build/tb_cpu.vcd for a waveform viewer
make lint                          # Verilator -Wall lint (needs verilator)
make mutation                      # bug-injection test of the testbenches (~2 minutes)
make check-programs                # hex files match programs/src/*.S (needs RISC-V binutils)
```

Run from the repository root: the testbenches load `programs/*.hex` and `tb/data/*.hex` with relative paths.

## 2. Methodology

* **Self-checking.** Every testbench compares results against expected values and counts checks and failures. A failing check prints a `[FAIL]` line with the got/expected values. The testbench ends with `RESULT: PASS`, or `RESULT: FAIL` plus `$fatal` (non-zero exit status). A testbench that executes **zero** checks fails.
* **No hard-coded success.** `PASS` is printed only when `failures == 0 && checks > 0`. `scripts/run_tests.sh` additionally requires exit status 0, the `RESULT: PASS` line, no `[FAIL]` line, no simulator `WARNING`/`ERROR`/`FATAL` line, and at least one check - so a crash, a silent early exit or a swallowed failure cannot be reported as a pass. `make compile` treats any compiler output (warnings included) as an error.
* **Independent expected values.** The expected values do not come from the RTL under test:
  * every machine-code word used in the decoder, immediate and CPU tests was produced by the **GNU assembler** (`riscv64-linux-gnu-as`), not hand-encoded, and was disassembled again to confirm it says what was intended;
  * `tb_alu` compares against reference formulas written differently from the RTL (33-bit add, two's-complement subtract, De Morgan logic, sign-split compare);
  * `tb_immediate_generator` round-trips random immediates through an encoder written from the RISC-V format diagrams (the inverse mapping);
  * `tb_decoder` builds each word from separately chosen fields and checks it against an independent classification table;
  * `tb_register_file` and `tb_memory` compare against shadow models;
  * the CPU test programs' final register and memory values, and their cycle counts, were worked out by hand from the assembly (link values and addresses were read from the assembler's disassembly), not copied from simulator output. The expected register/memory values are also written in each `programs/src/*.S` header.
* **Deterministic.** Random stimulus uses an xorshift32 generator with a fixed seed (`tb/tb_util.svh`), not `$urandom`, so every run is identical.
* **Whole-state checking.** For every CPU program, *all 32 registers* and *all 256 data-memory words* are compared, not just the interesting ones, so unexpected extra writes are caught. The state is then checked again after 8 more clock cycles to prove it stays frozen.

## 3. Testbenches

Check counts are from the run in section 6.

| Testbench | Module(s) | What it verifies | Checks |
|---|---|---|--:|
| `tb/tb_alu.sv` | `alu` | Directed vectors for ADD/SUB/AND/OR/XOR/SLT incl. wrap-around, INT_MIN/INT_MAX corners, `zero` flag, undefined op codes -> 0; 20 000 constrained-random vectors against reference formulas | 40 078 |
| `tb/tb_register_file.sv` | `register_file` | Reset clears all; reset beats a simultaneous write; **x0 reads 0 and ignores writes** (also checks the raw x0 storage cell); all x1-x31 writable and readable through both ports; write-enable low holds; read-during-write returns the old value; a write disturbs no other register; 5 000 random operations vs shadow model | 11 262 |
| `tb/tb_decoder.sv` | `decoder` | The 16 supported instructions (all fields); 28 unsupported RV32I/M/Zicsr instructions, all-zero and all-one words -> illegal; **exhaustive sweep of opcode x funct3 x funct7 (131 072 combinations)** proving exactly 2 182 (opcode, funct3, funct7) combinations are accepted (the 16 instructions, with the immediate-field bits free) and all others are illegal | 1 048 769 |
| `tb/tb_control_unit.sv` | `control_unit` | Full control-signal table for the 16 instructions; ILLEGAL and all 15 undefined `insn` codes have no side effects; structural invariants over all 32 codes | 358 |
| `tb/tb_immediate_generator.sv` | `immediate_generator` | I/S/B/J immediates: 56 directed assembler-encoded cases at the extremes (-2048, 2047, -4096, 4094, -1 MiB, ... and 0x555/0xAAA bit patterns), 16 000 random round trips (4 000 per format), sign extension, bit 0 of B/J always 0 | 16 464 |
| `tb/tb_memory.sv` | `instruction_memory`, `data_memory` | ROM loading via `INIT_FILE`, default zero contents, low address bits ignored, out-of-range fetch returns 0 (no aliasing), loading `programs/arithmetic.hex`; RAM zero-init, round trips, read gating, synchronous write timing, misaligned and out-of-range flags, **suppressed faulting writes with no wrap-around alias**, flags raised only on an actual access, 6 000 random accesses vs shadow model | 18 196 |
| `tb/tb_cpu.sv` | `cpu_top` (complete CPU) | 15 programs (section 4), reset behaviour (section 5), `IMEM_INIT` and `RESET_PC` parameters | 10 571 |

## 4. CPU test programs

Sources are in `programs/src/*.S` (with the expected final state in each header); `programs/*.hex` is generated from them by `scripts/asm2hex.py` and each word is annotated with its disassembly. "Cycles" is the number of clock edges from reset release until the PC reaches its final value; for straight-line code it equals the instruction count, confirming one instruction per cycle.

| Program | Exercises | Cycles | Final PC | End state |
|---|---|--:|--:|---|
| `arithmetic` | ADD SUB AND OR XOR SLT ADDI ANDI ORI XORI SLTI; sign-extended immediates; wrap-around; signed compare; x0 writes ignored; all of x1-x31 | 37 | `0x94` | self-loop |
| `memory` | LW/SW: base+offset, negative and large offsets, first/last data word, x0 as base/data/destination, load-use in consecutive instructions, overwrite | 32 | `0x80` | self-loop |
| `branch` | BEQ/BNE taken and not taken, forward/backward, negative operands, loops, equality that differs only in bit 31, a not-taken branch with a misaligned offset (must not trap) | 137 | `0xA8` | self-loop |
| `jump` | JAL link = PC+4, forward/backward/long jumps, `JAL x0` (no link), link in x31, zero (illegal) words that must be jumped over | 16 | `0x1E0` | self-loop |
| `fibonacci` | loops + LW/SW (stores fib(0..15), sums them back = 1596), builds INT_MIN by doubling, signed SLT at the INT_MIN/INT_MAX boundary | 304 | `0x88` | self-loop |
| `trap_illegal` | unsupported `SLL` traps and does not execute | 2 | `0x8` | `ILLEGAL_INSN` |
| `trap_runoff` | running off the end of a program (0x00000000) traps | 1 | `0x4` | `ILLEGAL_INSN` |
| `trap_load_misaligned` | `LW` address 2: traps, destination register unchanged | 2 | `0x8` | `DATA_MISALIGNED` |
| `trap_store_misaligned` | `SW` address 6: traps, data memory untouched (no write to the word containing it) | 2 | `0x8` | `DATA_MISALIGNED` |
| `trap_store_range` | `SW` address 1024: traps, no wrap-around onto word 0 | 2 | `0x8` | `DATA_OUT_OF_RANGE` |
| `trap_load_range` | `LW` address 0xFFFFFFFC: traps, destination register unchanged | 2 | `0x8` | `DATA_OUT_OF_RANGE` |
| `trap_jal_misaligned` | `JAL` to a misaligned target: traps, link register **not** written | 1 | `0x4` | `FETCH_MISALIGNED` |
| `trap_branch_misaligned` | taken `BEQ` to a misaligned target traps | 1 | `0x4` | `FETCH_MISALIGNED` |
| `trap_fetch_range_jal` | `JAL` +2048 beyond instruction memory: link written, trap at the target address | 1 | `0x800` | `ILLEGAL_INSN` |
| `trap_fetch_range_branch` | taken `BEQ` +2048 (B-immediate bit 11) beyond instruction memory | 2 | `0x804` | `ILLEGAL_INSN` |

For the five normal programs, an independent hand count of the dynamic instruction path (for example 4 + 16x7 + 3 + 16x5 + 4 + 31x3 + 6 + 2 = 304 for `fibonacci`) matches the simulated cycle count.

## 5. Reset and trap behaviour (in `tb_cpu`)

* power-up reset, then run;
* reset **in the middle** of a program, then run it to completion again (identical result);
* reset after a completed program: PC = 0, registers cleared, `halted` and `trap_cause` cleared, **data memory retained**, identical re-run;
* reset after a trap: the CPU runs again and traps identically;
* a `SW` executing in the cycle in which `rst` is asserted must not write memory;
* after every program, state frozen for 8 further cycles (a halted CPU executes nothing);
* parameter-loaded program (`IMEM_INIT`) and a non-zero `RESET_PC`.

## 6. Captured results

Output of `make test` after a clean build (`make clean`), Icarus Verilog 12.0, 4.2 s wall clock:

```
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

Other runs on the same code:

| Command | Tool | Result |
|---|---|---|
| `make compile` | Icarus Verilog 12.0, `-g2012 -Wall` | no compiler output (no warnings) |
| `make lint` | Verilator 5.020, `--lint-only -Wall` | no warnings (no latches, combinational loops, width or unused-signal issues) |
| `make check-programs` | GNU binutils 2.42 | all 15 hex files match their sources |
| `make mutation` | iverilog + this repo's tests | **55 of 55 mutants killed**, 0 survived (section 7) |

## 7. Mutation testing: do the tests catch bugs?

A passing testbench only means something if it would fail on a broken design. `scripts/mutation_test.py` injects one deliberate bug at a time into a *copy* of the repository and runs `make test` on it. A mutant is **killed** if the suite fails.

The 55 mutants cover: ALU operations and flags (6), register file and x0 (5), immediate formats and sign extension (6), decoder strictness and field extraction (8), control-signal values (6), PC step/target/reset (5), memory alignment/range/aliasing/gating (6), and top-level behaviour - branch polarity, misaligned-target traps, trap gating, load/store address and data, reset and halt handling, write-back select (13). The full list with descriptions is in the script.

Result on the final code: **55 killed, 0 survived, 0 invalid**.

How it was used during development: the first full run killed 51 of 52 compilable mutants; the survivor (`dmem_rdata_not_gated`) was a genuine gap - the data memory's "read data is 0 unless reading" property was never exercised with a store in flight - so a test was added and the mutant is now killed. One mutant failed to compile because of an Icarus limitation and was rewritten.

Limits of this evidence: the mutants were written by the author of the tests, so they show the tests are sensitive to the classes of bug that were thought of, not to all bugs. 100 % mutation score is not a proof of correctness.

## 8. What is NOT verified

* **No synthesis and no hardware.** `make lint` (Verilator) found no latches, combinational loops or width problems, and the RTL uses only synthesisable constructs, but it has **not been synthesised** by any tool. (Yosys 0.33's built-in SystemVerilog frontend, the version in Ubuntu 24.04, rejects `import` of the shared package, so the check could not be run; `sv2v` or a newer Yosys front end would be needed.) No timing analysis, no FPGA.
* **No compliance testing.** The official RISC-V architecture tests were not run. The design is an RV32I subset with non-standard trap behaviour, so it could not claim compliance anyway.
* **No formal verification.** Nothing is proved over all inputs except where a testbench sweeps an entire space (the decoder).
* **No code-coverage measurement.** Icarus Verilog does not provide it. Coverage claims rest on the directed requirement-by-requirement tests and the mutation results above.
* **Single simulator.** Only Icarus Verilog 12.0 was used. Other simulators and Icarus versions are untested.
* **GitHub Actions has not been run.** The workflow in `.github/workflows/ci.yml` is syntax-checked and every command in it was run locally on the same OS release (Ubuntu 24.04), but it has never executed on GitHub's runners.

## 9. Requirement traceability

| Required test area | Covered by |
|---|---|
| ALU operations | `tb_alu`; CPU programs `arithmetic`, `fibonacci` |
| Register file | `tb_register_file`; every CPU program (all 32 registers compared) |
| x0 behaviour | `tb_register_file` (reads, writes, storage cell); `arithmetic`, `memory`, `jump` (x0 as source/destination/base/link); mutants `rf_x0_*` |
| Instruction decoding | `tb_decoder` (directed + exhaustive sweep), `tb_control_unit` |
| Immediate generation | `tb_immediate_generator`; branch/jump/memory programs for end-to-end use |
| Load and store | `tb_memory`; CPU program `memory`, `fibonacci`; `trap_*_misaligned`, `trap_*_range` |
| Branch conditions | `branch` (taken/not-taken, forward/backward, equality at bit 31); `trap_branch_misaligned`, `trap_fetch_range_branch` |
| Jump behaviour | `jump`; `trap_jal_misaligned`, `trap_fetch_range_jal` |
| Complete CPU execution | `tb_cpu` (15 programs, reset, parameters) |
| Unsupported instructions never execute | `tb_decoder` sweep; `trap_illegal`, `trap_runoff`; mutant `dec_unknown_opcode_executes` |
