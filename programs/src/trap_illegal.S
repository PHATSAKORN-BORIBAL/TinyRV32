# trap_illegal.S - an unsupported instruction (SLL) must trap, not execute.
# Expected: halted, cause ILLEGAL_INSN, pc = 8, x1 = 1, x2 = 2,
#           x3 = 0 (SLL would have produced 1 << 2 = 4), x4 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 1
    addi x2, x0, 2
    sll  x3, x1, x2          # not supported by TinyRV32
    addi x4, x0, 4           # must never execute
