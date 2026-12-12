# TinyRV32 - Technical Report

**Project:** TinyRV32, a single-cycle 32-bit RISC-V CPU (RV32I **subset**) in SystemVerilog
**Status:** simulation-verified with Icarus Verilog 12.0; not synthesised; not compliance-tested
**Date of the results quoted:** 2026-12-12

## 1. Summary

TinyRV32 fetches, decodes and executes 16 RV32I instructions (6 R-type, 5 I-type ALU, `LW`, `SW`, `BEQ`, `BNE`, `JAL`) in one clock cycle each. It consists of 10 RTL modules and a shared package, 7 self-checking testbenches (1 145 698 checks), 15 test programs assembled by the GNU assembler, a Makefile flow, and a GitHub Actions workflow.

On the final code, `make test` passes all 7 testbenches; Verilator `-Wall` lint is clean; a mutation test that injects 55 bugs one at a time is killed by the testbenches 55 times out of 55. The design has **not** been synthesised, has not run on hardware, and has not been checked against the RISC-V compliance tests; the GitHub Actions workflow has not been run on GitHub. Section 9 lists this and everything else that is not claimed.

## 2. Design decisions

| Decision | Reason | Consequence |
|---|---|---|
| **Single-cycle**, CPI = 1 | Simplest correct microarchitecture; every instruction is one combinational path, so the datapath can be read straight from the block diagram | Long critical path; no frequency claimed |
| **Harvard memories**, both at address 0 | Instruction ROM and data RAM can be accessed in the same cycle with no structural hazard; no self-modifying code | Two 1 KiB address spaces; code cannot be read as data |
| **Word-only memory**, aligned | The subset has only `LW`/`SW`; byte lanes and read-modify-write would be untested complexity | Misaligned access is a trap, not a split access |
| **One adder for `pc + imm`** | Branch and JAL targets are both PC-relative | Fewer components; the target is computed even when not used |
| **Branch compare = ALU `SUB` + `zero`** | Reuses the ALU instead of adding a comparator | Branch decision is after the ALU; fine for single-cycle |
| **Decoder identifies the instruction; control unit maps it to signals** | Separates "what is this word" (and strictness) from "what does it do". The decoder's exact `opcode/funct3/funct7` matching is the single place that decides legality | The decoder testbench can exhaustively sweep legality; the control table is a plain case statement |
| **Strict decoding, trap on anything else** | Requirement: unsupported instructions must not silently execute. For R-type `funct7` is checked; for I-type it is not (those bits are immediate) | Every word outside the 16 exact encodings halts the CPU |
| **Trap = halt, no CSRs** | Defines every fault without building an exception architecture; the CPU stops in a state a testbench can inspect | Not RISC-V-compliant exception behaviour (documented in `docs/isa-support.md`) |
| **Faulting instruction has no effect; `pc` stays on it** | Precise, easily testable semantics | The commit gate in `cpu_top` has to cover register write and PC update |
| **Illegal fetches return `0x00000000`** | Zero is an illegal RV32 instruction, so uninitialised or out-of-range instruction memory traps by itself, with no extra fetch-fault path | Cause is reported as `ILLEGAL_INSN`, not a distinct fetch fault |
| **No aliasing on out-of-range accesses** | Wrapping an address would silently corrupt data (a store to 1024 would hit word 0) | Extra range comparator; explicit tests |
| **Synchronous active-high reset, registers cleared** | Deterministic, easy to reason about; all registers start at 0 | Register file cannot map onto RAM blocks (irrelevant for 32 registers) |
| **Memories not reset** | Matches real RAM/ROM; reset clears only CPU state | A program re-run after reset sees leftover data memory (documented and tested) |
| **Typed enums in a package** | Readable RTL and testbenches; no magic numbers | Requires a front end that supports packages (see 9) |
| **Test programs written in assembly and assembled by GNU `as`** | Machine code that is independent of my own encoding | Needs RISC-V binutils only to regenerate the (committed) hex |

## 3. Datapath operation

See `docs/architecture.md` for the diagram. One instruction, step by step:

1. `instruction_memory` returns `instr = ROM[pc]` (combinationally).
2. `decoder` yields `rd/rs1/rs2` and `insn`; `control_unit` turns `insn` into `reg_write`, `alu_src_imm`, `alu_op`, `imm_sel`, `mem_read`, `mem_write`, `wb_sel`, `branch_eq`, `branch_ne`, `jump`; `immediate_generator` builds `imm`.
3. `register_file` returns `rs1_data`, `rs2_data` (x0 -> 0).
4. The ALU computes `rs1_data OP (alu_src_imm ? imm : rs2_data)`.
5. `data_memory` uses the ALU result as the address; `LW` reads, `SW` writes `rs2_data` at the clock edge.
6. `writeback` picks `alu_result`, `dmem_rdata` or `pc+4`.
7. `cpu_top` computes `take_target = jump | (branch_eq & zero) | (branch_ne & ~zero)` and the trap cause.
8. At the clock edge, if `commit`: `rd <- wb_data` (if `reg_write`), `pc <- take_target ? pc+imm : pc+4`. If a trap occurred: `halted <- 1`, `trap_cause <- cause`, nothing else changes.

## 4. Control logic

`control_unit` is a single `case (insn)` with safe defaults (every side-effecting signal 0) assigned first, so `INSN_ILLEGAL`, or any undefined enumeration value, needs no special case. The full table is in `docs/architecture.md`; the main points:

* R-type vs I-type differ only in `alu_src_imm`; the ALU operation comes straight from the instruction.
* `LW` and `SW` both use the ALU as an adder (`rs1 + imm`); only `imm_sel` (I vs S) and `mem_read`/`mem_write` differ.
* `BEQ`/`BNE` use `alu_op = SUB`; they differ only in which of `branch_eq`/`branch_ne` is set.
* `JAL` has `reg_write = 1`, `wb_sel = PC+4` and `jump = 1`; the ALU result is unused.

**Trap and commit logic** (in `cpu_top`) is the one piece of control that is not in the control unit:

```
cause_now = illegal                       ? ILLEGAL_INSN
          : take_target & pc_target[1]    ? FETCH_MISALIGNED
          : dmem_misaligned               ? DATA_MISALIGNED
          : dmem_out_of_range             ? DATA_OUT_OF_RANGE
          :                                 NONE
commit    = ~halted & (cause_now == NONE)
```

`commit` gates the register write enable and the PC update. The data-memory write enable is *not* gated by `commit`: the memory's fault flags feed `commit`, so doing so would be a combinational loop. Instead `data_memory` suppresses its own faulting writes, and `cpu_top` gates the enable with `~halted & ~rst`.

## 5. Instruction execution examples

**`lw x5, -4(x3)` at pc = 0x20** with `x3 = 0x64`:
decoder: `opcode = 0000011`, `funct3 = 010` -> `INSN_LW`. Control: `reg_write = 1`, `alu_src_imm = 1`, `alu_op = ADD`, `imm_sel = I`, `mem_read = 1`, `wb_sel = MEM`. Immediate: `instr[31:20] = 0xFFC` -> `0xFFFFFFFC` (-4). ALU: `0x64 + 0xFFFFFFFC = 0x60`. Data memory: address `0x60` is aligned and in range, read data = `mem[0x18]`. Write-back selects memory data; at the edge `x5 <- mem[0x18]` and `pc <- 0x24`.

**`beq x1, x2, .+16` at pc = 0x0C**, `x1 = x2 = 5`: B-immediate = 16. ALU `SUB`: `5 - 5 = 0`, `zero = 1`; `branch_eq & zero` -> `take_target = 1`. `pc_target = 0x0C + 16 = 0x1C`, bit 1 is 0 (aligned) -> no trap. At the edge `pc <- 0x1C`; no register is written.

**`jal x1, .+6` at pc = 0x04** (a test case): J-immediate = 6; `pc_target = 0x0A`, bit 1 is set -> `FETCH_MISALIGNED`. `commit = 0`: `x1` is **not** written, `pc` stays `0x04`, `halted <- 1`. (Test `trap_jal_misaligned`.)

**`sll x3, x1, x2`**: `opcode = 0110011`, `funct3 = 001` - not in the R-type list -> `INSN_ILLEGAL`: all control signals 0, `cause_now = ILLEGAL_INSN`, nothing executes. (Test `trap_illegal`: `x3` stays 0, where an executed `SLL` would give 4.)

## 6. Verification methodology (summary)

The full description is in `docs/verification.md`. Principles:

1. **Self-checking, fail-loud.** Every testbench counts checks and failures; zero checks is a failure; `scripts/run_tests.sh` independently requires exit status 0, a `RESULT: PASS` line, no `[FAIL]` lines and no simulator warnings.
2. **Independent oracles.** All test machine code comes from the GNU assembler. Unit tests use reference formulas written differently from the RTL, an inverse immediate encoder, and shadow models. Expected CPU end states and cycle counts were derived by hand.
3. **Exhaustive where cheap.** The decoder is swept over all 131 072 (opcode, funct3, funct7) combinations; exactly 2 182 are accepted.
4. **Whole-state comparison** of all registers and all data-memory words for every program, repeated after 8 more cycles.
5. **Requirement-driven programs**, including 10 trap programs that check that a faulting instruction leaves no trace.
6. **Mutation testing** to measure whether the tests can fail.
7. **Static lint** with Verilator.

## 7. Results

All from the final code; commands and output in `docs/verification.md`.

| Check | Result |
|---|---|
| `make test` (7 testbenches, Icarus Verilog 12.0) | 7/7 pass, 1 145 698 checks, 0 failures, ~4 s |
| Compile `-g2012 -Wall` | no warnings |
| `make lint` (Verilator 5.020 `-Wall`) | no warnings |
| `make check-programs` | 15/15 hex files match their assembly |
| `make mutation` | 55 mutants: 55 killed, 0 survived, 0 invalid |
| Cycle counts (CPI = 1) | arithmetic 37, memory 32, branch 137, jump 16, fibonacci 304 - each equal to the hand-counted dynamic instruction path |

## 8. Problems found and how they were resolved

These are recorded because they show what the verification did and did not catch.

1. **Mutation testing found a test gap.** The first mutation run killed 51 of 52 compilable mutants. The survivor, `dmem_rdata_not_gated` (data memory driving `rdata` during a store), was invisible to every test because `rdata` is only consumed by loads. A unit test was added in `tb_memory` and the mutant is now killed.
2. **A documentation claim exposed an RTL bug.** While writing the documentation, the statement "reset takes precedence over everything in the same cycle" was checked against the code and was false: a `SW` executing in the reset cycle still wrote data memory. A failing test was written first (it failed with `dmem[25] = 0x123`), then the write enable was gated with `~rst`, the test passed, and a matching mutant (`top_store_during_reset`) was added.
3. **`RESET_PC` was an untested parameter.** It was either to be tested or removed; a test (start at address 8, skipping the first two instructions) and a mutant were added.
4. **Tool limitations worked around.** Icarus Verilog 12 cannot bind a `parameter string` passed down a hierarchy (the instruction-memory file name is an untyped parameter), rejects enum-valued ternaries (`if`/`else` is used in the decoder), and does not support constant bit-selects inside `always_*` blocks (the immediate generator slices in `assign` statements). Compiler warnings are treated as errors so these cannot creep back in.
5. **Yosys 0.33 could not be used for a synthesis check.** Its built-in SystemVerilog front end rejects `import pkg::*` in every position, so no synthesis was run (see 9). Verilator lint is used instead and found only two harmless "unused bit" warnings, which were fixed with explicit `unused_ok` declarations.
6. **Two of my own testbench constructs were wrong** and were fixed during development: a sign-extension check expression that did not test what it claimed, and an address generator whose mode-select bits were also part of the address (which would have left most memory words untested by the random test).
7. **The first generated decoder test vectors for branches and JAL were wrong**: GNU `as` treats a bare number operand (`beq x1,x2,16`) as an absolute target, so several words did not match their instruction names. The vectors now use `.+N` forms, and every generated word is disassembled and compared with its source text before use.

## 9. Limitations and what is not claimed

* **RV32I subset.** Not full RV32I; never claim compliance. No compliance suite was run.
* **Not synthesised.** Lint-clean and written with synthesisable constructs, but no synthesis, place-and-route, or timing analysis was done; no frequency or resource figures exist. The shared package needs a front end that supports it (`sv2v`, newer Yosys front end, or a vendor tool).
* **Not run on hardware.** Simulation only.
* **One simulator.** Only Icarus Verilog 12.0 was used.
* **No formal verification, no code-coverage tool.** Coverage is argued from requirement-driven tests, the exhaustive decoder sweep and the mutation results. The mutants are hand-written by the same author and are not a complete bug model.
* **GitHub Actions not executed.** The workflow runs on `ubuntu-24.04` and consists of commands that were run locally on Ubuntu 24.04; it has not been run on GitHub.
* **Traps halt.** Non-standard exception behaviour.
* **Fixed small memories**; hex files assume the default 256-word instruction memory.
* **Behavioural memories** (initialised in `initial` blocks) rather than technology-specific blocks.

## 10. Acceptance criteria check

| Criterion | Status | Evidence |
|---|---|---|
| All specified modules implemented | Done | `rtl/` (PC, instruction memory, decoder, control unit, register file, ALU, immediate generator, data memory, write-back, CPU top, plus the shared package) |
| All supported instructions execute correctly | Verified in simulation | `tb_cpu` programs, `tb_alu`, `tb_decoder`; section 7 |
| Testbench checks expected results | Done | Self-checking, independent expected values, mutation test |
| Compiles with Icarus Verilog | Verified | `make compile`, no warnings |
| Automated testing configured | Configured; not yet run on GitHub | `.github/workflows/ci.yml` |
| Documentation complete | Done | `README.md`, `docs/`, this report |
| No secrets or unnecessary build artifacts | Verified | `.gitignore` excludes `build/`, `*.vvp`, `*.vcd`, `*.zip`; secret/pattern scan and file listing run before packaging |
| Repository ready for GitHub | Ready | `docs/publishing.md` |
