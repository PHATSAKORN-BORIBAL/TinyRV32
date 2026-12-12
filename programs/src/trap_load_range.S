# trap_load_range.S - LW from a very high address (0xFFFFFFFC, aligned) traps
# and must not write the destination register.
# Expected: halted, cause DATA_OUT_OF_RANGE, pc = 8, x2 = 77 (unchanged), x3 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, -4
    addi x2, x0, 77
    lw   x2, 0(x1)           # address 0xFFFFFFFC: out of range
    addi x3, x0, 3           # must never execute
