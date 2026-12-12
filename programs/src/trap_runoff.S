# trap_runoff.S - running off the end of a program executes uninitialised
# instruction memory (0x00000000), which is an illegal instruction.
# Expected: halted, cause ILLEGAL_INSN, pc = 4, x1 = 1.
    .text
    .globl _start
_start:
    addi x1, x0, 1
