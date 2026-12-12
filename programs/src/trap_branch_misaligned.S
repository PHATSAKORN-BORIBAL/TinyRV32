# trap_branch_misaligned.S - a TAKEN branch whose target is not 4-byte aligned
# traps. (A not-taken branch with such an offset is tested in branch.S.)
# Expected: halted, cause FETCH_MISALIGNED, pc = 4, x1 = 5, x2 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 5
    beq  x1, x1, .+6         # taken, target = 4 + 6 = 10: misaligned
    addi x2, x0, 2           # must never execute
