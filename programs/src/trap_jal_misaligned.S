# trap_jal_misaligned.S - JAL whose target is not 4-byte aligned traps; the link
# register must not be written.
# Expected: halted, cause FETCH_MISALIGNED, pc = 4, x1 = 77 (unchanged), x2 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 77
    jal  x1, .+6             # target = 4 + 6 = 10: misaligned
    addi x2, x0, 2           # must never execute
