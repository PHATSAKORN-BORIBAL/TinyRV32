# Instruction set support

TinyRV32 implements a **16-instruction subset of RV32I** (the RISC-V 32-bit base integer instruction set, user level).
**It is not full RV32I and must not be described as RV32I-compliant.** No RISC-V compliance suite has been run against it.

## 1. Supported instructions

Notation: `x[r]` is register `r`; `sext()` sign-extends to 32 bits; all arithmetic is modulo 2^32; `pc` is the address of the instruction itself. Every instruction below also does `pc <- pc + 4` unless stated otherwise. A write to `x0` is always discarded.

### R-type (`opcode = 0110011`)

| Instruction | funct7 | funct3 | Operation |
|---|:-:|:-:|---|
| `ADD  rd, rs1, rs2` | `0000000` | `000` | `x[rd] <- x[rs1] + x[rs2]` |
| `SUB  rd, rs1, rs2` | `0100000` | `000` | `x[rd] <- x[rs1] - x[rs2]` |
| `AND  rd, rs1, rs2` | `0000000` | `111` | `x[rd] <- x[rs1] & x[rs2]` |
| `OR   rd, rs1, rs2` | `0000000` | `110` | `x[rd] <- x[rs1] \| x[rs2]` |
| `XOR  rd, rs1, rs2` | `0000000` | `100` | `x[rd] <- x[rs1] ^ x[rs2]` |
| `SLT  rd, rs1, rs2` | `0000000` | `010` | `x[rd] <- (signed x[rs1] < signed x[rs2]) ? 1 : 0` |

### I-type ALU (`opcode = 0010011`, 12-bit immediate, sign-extended; `funct7` is part of the immediate and is not checked)

| Instruction | funct3 | Operation |
|---|:-:|---|
| `ADDI rd, rs1, imm` | `000` | `x[rd] <- x[rs1] + sext(imm)` |
| `SLTI rd, rs1, imm` | `010` | `x[rd] <- (signed x[rs1] < signed sext(imm)) ? 1 : 0` |
| `XORI rd, rs1, imm` | `100` | `x[rd] <- x[rs1] ^ sext(imm)` (`XORI rd, rs, -1` is bitwise NOT) |
| `ORI  rd, rs1, imm` | `110` | `x[rd] <- x[rs1] \| sext(imm)` |
| `ANDI rd, rs1, imm` | `111` | `x[rd] <- x[rs1] & sext(imm)` |

### Load / store (word only, funct3 `010`)

| Instruction | opcode | Operation |
|---|:-:|---|
| `LW rd, imm(rs1)` | `0000011` | `addr <- x[rs1] + sext(imm)`; `x[rd] <- mem32[addr]` |
| `SW rs2, imm(rs1)` | `0100011` | `addr <- x[rs1] + sext(imm)`; `mem32[addr] <- x[rs2]` |

`addr` must be a multiple of 4 and inside data memory, otherwise the instruction traps and has no effect (see [architecture.md](architecture.md#6-reset-and-traps)).

### Branch (`opcode = 1100011`, 13-bit signed byte offset, always even)

| Instruction | funct3 | Operation |
|---|:-:|---|
| `BEQ rs1, rs2, offset` | `000` | `if x[rs1] == x[rs2]: pc <- pc + sext(offset)` else `pc <- pc + 4` |
| `BNE rs1, rs2, offset` | `001` | `if x[rs1] != x[rs2]: pc <- pc + sext(offset)` else `pc <- pc + 4` |

The target is relative to the address of the branch itself (not `pc + 4`). If the branch is taken and the target is not a multiple of 4, the CPU traps (`FETCH_MISALIGNED`). A branch that is *not* taken never traps, whatever its offset. Offset range: -4096 .. +4094 bytes.

### Jump (`opcode = 1101111`, 21-bit signed byte offset, always even)

| Instruction | Operation |
|---|---|
| `JAL rd, offset` | `x[rd] <- pc + 4`; `pc <- pc + sext(offset)` |

`JAL x0, offset` is an unconditional jump with no link. The link value is the address of the *next* instruction. A misaligned target traps (`FETCH_MISALIGNED`) and the link register is **not** written. Offset range: -1 MiB .. +1 MiB - 2 bytes (the instruction memory is far smaller, so larger offsets reach unmapped addresses and trap).

## 2. Immediate formats

All immediates are sign-extended from `instr[31]`.

| Format | Used by | Immediate bits (`imm[hi:lo]` = `instr[...]`) |
|---|---|---|
| I | ADDI, ANDI, ORI, XORI, SLTI, LW | `imm[11:0] = instr[31:20]` |
| S | SW | `imm[11:5] = instr[31:25]`, `imm[4:0] = instr[11:7]` |
| B | BEQ, BNE | `imm[12] = instr[31]`, `imm[11] = instr[7]`, `imm[10:5] = instr[30:25]`, `imm[4:1] = instr[11:8]`, `imm[0] = 0` |
| J | JAL | `imm[20] = instr[31]`, `imm[19:12] = instr[19:12]`, `imm[11] = instr[20]`, `imm[10:1] = instr[30:21]`, `imm[0] = 0` |

## 3. Unsupported instructions

Any word that is not exactly one of the 16 encodings above decodes as **illegal** and **traps** (`TRAP_ILLEGAL_INSN`): the CPU halts with no side effects. It is never executed as some other instruction. Specifically *not* implemented:

* shifts: `SLL`, `SRL`, `SRA`, `SLLI`, `SRLI`, `SRAI`
* unsigned compare: `SLTU`, `SLTIU`
* sub-word memory access: `LB`, `LH`, `LBU`, `LHU`, `SB`, `SH`
* branches: `BLT`, `BGE`, `BLTU`, `BGEU`
* jumps / upper immediates: `JALR`, `LUI`, `AUIPC`
* system: `ECALL`, `EBREAK`, `FENCE`, CSR instructions
* the M, A, F, D, C and every other extension
* compressed (16-bit) instructions

`tb_decoder` checks 28 of these explicitly (using encodings produced by the GNU assembler), and sweeps the entire opcode x funct3 x funct7 space (131 072 combinations) to prove that exactly the 16 supported encodings are accepted.

Without shifts, `LUI`, `AUIPC` or `JALR`, practical programs are limited: constants beyond +/-2047 must be built with `ADD`/`ADDI`, there is no subroutine return, and no indirect jump. The test programs work within these limits (for example, `fibonacci.S` builds `0x80000000` by doubling 1 thirty-one times).

## 4. Differences from the RISC-V specification

Even for the instructions it does implement, TinyRV32 differs from a full RV32I core in these ways:

| Topic | RISC-V (full RV32I) | TinyRV32 |
|---|---|---|
| Exceptions | Instruction-address-misaligned, illegal-instruction, load/store faults are taken via the trap mechanism (CSRs, handler) | No CSRs or handlers. The first trap halts the CPU permanently until reset. |
| Misaligned `LW`/`SW` | Allowed to be supported or to trap | Always traps |
| Memory map | Single address space | Two separate 1 KiB address spaces (Harvard), both starting at 0 |
| Fetch from unmapped address | Instruction access fault | Returns `0x00000000`, which traps as an illegal instruction |
| Registers after reset | Undefined (only `x0` defined) | All zero |
| Writes to `x0` | Discarded | Discarded (same) |
| `SLT` | Signed compare | Signed compare (same) |
| Arithmetic overflow | Wraps, no exception | Wraps, no exception (same) |
