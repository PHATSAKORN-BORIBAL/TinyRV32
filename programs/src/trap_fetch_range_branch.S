# trap_fetch_range_branch.S - taken BEQ to an aligned address beyond instruction
# memory (4 + 2048 = 2052). Exercises B-immediate bit 11 end to end.
# Expected: halted, cause ILLEGAL_INSN, pc = 2052, x1 = 5.
    .text
    .globl _start
_start:
    addi x1, x0, 5
    beq  x1, x1, .+2048      # target 4 + 2048
