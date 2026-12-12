# trap_fetch_range_jal.S - JAL to an aligned address beyond instruction memory
# (2048 >= 1 KiB). The fetch returns 0x00000000, an illegal instruction, so the
# CPU traps at the target address; the link register IS written by the JAL.
# Expected: halted, cause ILLEGAL_INSN, pc = 2048, x1 = 4.
    .text
    .globl _start
_start:
    jal  x1, .+2048          # target 2048
