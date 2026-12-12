# trap_store_misaligned.S - SW to a non-word-aligned address traps and must not
# modify data memory (in particular not the word that contains the address).
# Expected: halted, cause DATA_MISALIGNED, pc = 8, all data memory words 0, x3 = 0.
    .text
    .globl _start
_start:
    addi x1, x0, 6
    addi x2, x0, 55
    sw   x2, 0(x1)           # address 6: misaligned
    addi x3, x0, 3           # must never execute
