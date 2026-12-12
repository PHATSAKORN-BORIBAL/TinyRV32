# TinyRV32 architecture

TinyRV32 is a **single-cycle, 32-bit RISC-V CPU** that implements a **16-instruction subset of RV32I**.
Every instruction is fetched, decoded, executed, and written back in one clock cycle (CPI = 1).
It is **not** a complete or compliant RV32I implementation; see [isa-support.md](isa-support.md) for exactly what is and is not implemented.

## 1. Block diagram

![Datapath](images/datapath.png)

*Solid arrows are the main data path; dotted arrows are the secondary paths (store data, branch/JAL offset, branch compare, link value). Source: [diagrams/datapath.mmd](diagrams/datapath.mmd).*

![Control and trap logic](images/control.png)

*Source: [diagrams/control.mmd](diagrams/control.mmd).*

## 2. Modules

| File | Module | Responsibility |
|---|---|---|
| `rtl/tinyrv32_pkg.sv` | `tinyrv32_pkg` | Opcode constants and the enumerated types shared by all modules (`insn_e`, `alu_op_e`, `imm_sel_e`, `wb_sel_e`, `trap_cause_e`). |
| `rtl/program_counter.sv` | `program_counter` | PC register, `pc+4`, and the branch/JAL target `pc+imm` (one adder serves both because both are PC-relative). Updates only when `advance` is high. |
| `rtl/instruction_memory.sv` | `instruction_memory` | Word-addressed ROM, combinational read, loaded with `$readmemh`. Out-of-range fetches return `0x00000000` (an illegal instruction). |
| `rtl/decoder.sv` | `decoder` | Extracts `opcode`, `rd`, `rs1`, `rs2`, `funct3`, `funct7` and identifies which of the 16 instructions the word is (`insn`), or `INSN_ILLEGAL`. |
| `rtl/control_unit.sv` | `control_unit` | Maps `insn` to the datapath control signals (table in section 4). All side-effect signals are 0 for `INSN_ILLEGAL`. |
| `rtl/immediate_generator.sv` | `immediate_generator` | Builds the sign-extended I, S, B or J immediate. |
| `rtl/register_file.sv` | `register_file` | 32 x 32-bit registers, two combinational read ports, one synchronous write port, `x0` hard-wired to 0. |
| `rtl/alu.sv` | `alu` | ADD, SUB, AND, OR, XOR, signed SLT, plus a `zero` flag. |
| `rtl/data_memory.sv` | `data_memory` | Word-addressed RAM, combinational read, synchronous write, with `misaligned` and `out_of_range` fault flags. |
| `rtl/writeback.sv` | `writeback` | Selects the register write data: ALU result, memory read data, or `pc+4`. |
| `rtl/cpu_top.sv` | `cpu_top` | Connects everything, makes the branch decision, detects traps, and gates every state change. |

`cpu_top` parameters: `IMEM_WORDS` (256), `DMEM_WORDS` (256), `IMEM_INIT` (hex file, `""` = all zero), `RESET_PC` (0).
`IMEM_WORDS` and `DMEM_WORDS` must be powers of two.

`cpu_top` ports: `clk`, `rst` (inputs); `pc`, `instr`, `halted`, `trap_cause` (observation outputs).

## 3. Datapath operation

Within one clock cycle, all of the following happens combinationally; the only state that changes is committed at the rising clock edge.

1. **Fetch.** `instruction_memory` returns the word at byte address `pc`.
2. **Decode.** `decoder` splits the word into fields and identifies the instruction. `control_unit` produces the control signals. `immediate_generator` builds the immediate selected by `imm_sel`. `register_file` returns `rs1_data` and `rs2_data` (both reads are combinational; `x0` reads as 0).
3. **Execute.** The ALU computes `rs1_data OP B`, where `B` is `rs2_data` or the immediate (`alu_src_imm`).
   * Arithmetic/logic instructions: the ALU result is the value to write.
   * `LW` / `SW`: the ALU result is the memory address `rs1 + offset`.
   * `BEQ` / `BNE`: the ALU computes `rs1 - rs2`; its `zero` flag says whether they are equal.
4. **Memory.** `data_memory` is accessed for `LW` (read) and `SW` (write, committed at the clock edge).
5. **Write-back.** `writeback` selects ALU result, memory data, or `pc+4`; `register_file` writes it to `rd` at the clock edge (writes to `x0` are discarded).
6. **Next PC.** `take_target = jump | (branch_eq & zero) | (branch_ne & ~zero)`. The PC becomes `pc+imm` if `take_target`, otherwise `pc+4`.

`cpu_top` additionally decides whether the instruction is allowed to commit (section 6).

## 4. Control signals

| Instruction | reg_write | alu_src_imm | alu_op | imm_sel | mem_read | mem_write | wb_sel | branch_eq | branch_ne | jump |
|---|:-:|:-:|---|:-:|:-:|:-:|---|:-:|:-:|:-:|
| ADD / SUB / AND / OR / XOR / SLT | 1 | 0 | per op | - | 0 | 0 | ALU | 0 | 0 | 0 |
| ADDI / ANDI / ORI / XORI / SLTI | 1 | 1 | per op | I | 0 | 0 | ALU | 0 | 0 | 0 |
| LW | 1 | 1 | ADD | I | 1 | 0 | MEM | 0 | 0 | 0 |
| SW | 0 | 1 | ADD | S | 0 | 1 | - | 0 | 0 | 0 |
| BEQ | 0 | 0 | SUB | B | 0 | 0 | - | 1 | 0 | 0 |
| BNE | 0 | 0 | SUB | B | 0 | 0 | - | 0 | 1 | 0 |
| JAL | 1 | 0 | - | J | 0 | 0 | PC+4 | 0 | 0 | 1 |
| *illegal* | 0 | 0 | - | - | 0 | 0 | - | 0 | 0 | 0 |

`-` means don't-care for that instruction. `tb_control_unit` checks every cell that is not `-` and, for all 32 possible `insn` codes, that the side-effecting signals are never asserted for an illegal or undefined code.

## 5. Memory model

TinyRV32 is a Harvard machine: instructions and data live in two separate memories, each starting at byte address 0.

| | Instruction memory | Data memory |
|---|---|---|
| Size (default) | 256 words = 1 KiB, byte addresses `0x000`-`0x3FF` | 256 words = 1 KiB, byte addresses `0x000`-`0x3FF` |
| Access | Fetch only; read-only (ROM) | `LW` (read) and `SW` (write) only |
| Read | Combinational | Combinational |
| Write | Never (not writable by the CPU) | Synchronous, on the rising clock edge |
| Granularity | 32-bit words, 4-byte aligned | 32-bit words, 4-byte aligned. **No byte or halfword accesses exist.** |
| Initial contents | `IMEM_INIT` file; words not in the file are `0x00000000` | All zero at time 0 |
| Cleared by reset? | No (contents are fixed) | **No.** `rst` does not clear data memory. |
| Out of range | Fetch returns `0x00000000` -> illegal instruction trap. No wrap-around. | Access traps (`DATA_OUT_OF_RANGE`). No wrap-around. |
| Misaligned | Not possible: a misaligned jump/branch target traps before the fetch | Access traps (`DATA_MISALIGNED`) |
| Endianness | n/a (whole words) | Whole words only, so byte order is not observable |

* A load or store address is `rs1 + sign_extend(imm12)` computed modulo 2^32, then checked. Addresses `0xFFFFFFFC` etc. are out of range, not wrapped to the bottom of memory (an offset that wraps the 32-bit sum around to a valid address is valid).
* A faulting access has no effect: a faulting store writes nothing, a faulting load does not write `rd`.
* Because instruction and data memory are separate address spaces, code cannot read or modify itself, and there is no memory-mapped I/O.
* The memories are behavioural models initialised in `initial` blocks (the way FPGA flows infer ROM contents / initialised RAM). They are not reset logic.

## 6. Reset and traps

### Reset
* Synchronous, active high (`rst`), sampled at the rising clock edge. Hold it for at least one clock edge.
* While `rst` is high: `pc <= RESET_PC`, every register `<= 0`, `halted <= 0`, `trap_cause <= TRAP_NONE`.
* `rst` beats everything else in the same cycle: no register or PC update happens, and a store that is executing in a reset cycle is suppressed (`tb_cpu` checks this).
* Instruction and data memories are **not** affected. After a reset the CPU re-runs the program from `RESET_PC` with cleared registers but with whatever is left in data memory. (`tb_cpu` verifies this.)
* Before the first reset the registers and PC are unknown (`X` in simulation). Always reset before use.

### Traps
There are no CSRs and no exception vectors. A trap simply stops the CPU in a well-defined state.

| `trap_cause` | Code | Raised when |
|---|:-:|---|
| `TRAP_NONE` | 0 | no trap |
| `TRAP_ILLEGAL_INSN` | 1 | the word is not one of the 16 supported instructions (includes `0x00000000`, so running off the end of a program, or fetching beyond instruction memory, traps) |
| `TRAP_FETCH_MISALIGNED` | 2 | a **taken** `BEQ`/`BNE`/`JAL` whose target has bit 1 set (the immediate is a multiple of 2, but instructions must be 4-byte aligned). A *not-taken* branch never traps. |
| `TRAP_DATA_MISALIGNED` | 3 | `LW`/`SW` address is not a multiple of 4 |
| `TRAP_DATA_OUT_OF_RANGE` | 4 | `LW`/`SW` address is at or beyond `4 * DMEM_WORDS` |

When the instruction at `pc` would raise a trap (and the CPU is not already halted):

* **no architectural state changes** - no register write, no memory write, no PC update;
* `halted` becomes 1 and `trap_cause` records the cause, at the clock edge;
* `pc` keeps the address of the faulting instruction (for a jump/branch into the weeds, that is the jump itself; for a fetch beyond memory, it is the bad address);
* the CPU stays halted until `rst`.

At most one cause applies to a given instruction (they belong to disjoint instruction classes), so there is no priority ambiguity; the code checks them in the order illegal, fetch-misaligned, data-misaligned, data-out-of-range.

The commit rule in `cpu_top`: `commit = ~halted & (cause_now == TRAP_NONE)`. `commit` enables the register write and the PC update. The data memory's write enable is gated by `~halted & ~rst` but not by `commit`, because the fault flags that feed `commit` come from the data memory itself (gating by `commit` would create a combinational loop); the data memory suppresses faulting stores on its own.

## 7. Timing notes

* The design is fully synchronous with a single clock. All memory reads and register reads are combinational, so the longest path is *instruction memory -> decoder -> register file -> ALU -> data memory -> write-back mux -> register file input*. No static timing analysis has been done, so no clock-frequency figure is claimed.
* The register file has no write-to-read forwarding. A read in the same cycle as a write returns the old value; this is invisible to programs because the next instruction sees the new value.
* A memory write and the reads of the next instruction never overlap in one cycle.
