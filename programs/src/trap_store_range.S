# trap_store_range.S - SW to the first address past data memory (1024) traps and
# must not alias onto word 0.
# Expected: halted, cause DATA_OUT_OF_RANGE, pc = 8, all data memory words 0, x3 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 1024
    addi x2, x0, 55
    sw   x2, 0(x1)           # address 1024: out of range
    addi x3, x0, 3           # must never execute
