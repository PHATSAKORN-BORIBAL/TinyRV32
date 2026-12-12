# trap_load_misaligned.S - LW from a non-word-aligned address traps and must
# not write the destination register.
# Expected: halted, cause DATA_MISALIGNED, pc = 8, x1 = 2, x2 = 77 (unchanged),
#           x3 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 2
    addi x2, x0, 77
    lw   x2, 0(x1)           # address 2: misaligned
    addi x3, x0, 3           # must never execute
