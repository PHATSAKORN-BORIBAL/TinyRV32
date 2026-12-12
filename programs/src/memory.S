# memory.S - LW / SW: base+offset addressing, negative and large offsets,
# store/load round trips, load-use in consecutive instructions, x0 as base,
# x0 as store data and as load destination, first/last words of data memory.
#
# Data memory is 256 words (byte addresses 0..1023). Final memory image
# (every other word stays 0):
#   [   0] = 0x00000123     [  96] = 0x00000123   [ 100] = 0x00000000
#   [ 104] = 0xFFFFFFFE     [ 108] = 0x00000246   [1000] = 0xFFFFFFFE
#   [1012] = 0x00000123     [1016] = 0x00000000   [1020] = 0x00000123
    .text
    .globl _start
_start:
    addi x11, x0, 77         # sentinels (overwritten with 0 below)
    addi x17, x0, 77

    addi x1,  x0, 100        # x1  = 100 (word-aligned base address)
    addi x2,  x0, 291        # x2  = 0x123
    sw   x2,  0(x1)          # mem[100] = 0x123
    lw   x3,  0(x1)         # x3  = 0x123
    addi x4,  x0, -2         # x4  = 0xFFFFFFFE
    sw   x4,  4(x1)          # mem[104] = 0xFFFFFFFE
    lw   x5,  4(x1)          # x5  = 0xFFFFFFFE (all 32 bits kept)
    sw   x2,  -4(x1)         # mem[96]  = 0x123 (negative offset)
    lw   x6,  -4(x1)         # x6  = 0x123
    add  x7,  x3, x5         # x7  = 0x123 + 0xFFFFFFFE = 0x121 (wraps)
    lw   x8,  0(x1)          # x8  = 0x123
    add  x9,  x8, x8         # x9  = 0x246 (uses the loaded value immediately)
    sw   x9,  8(x1)          # mem[108] = 0x246
    lw   x10, 8(x1)          # x10 = 0x246
    sw   x0,  0(x1)          # mem[100] = 0 (store x0)
    lw   x11, 0(x1)          # x11 = 0
    lw   x0,  4(x1)          # load into x0 must be discarded
    add  x12, x0, x2         # x12 = 0x123 (x0 still reads 0)
    sw   x2,  0(x0)          # mem[0] = 0x123 (x0 as base register)
    lw   x13, 0(x0)          # x13 = 0x123
    addi x14, x0, 1020       # x14 = 1020 = last word of data memory
    sw   x4,  0(x14)         # mem[1020] = 0xFFFFFFFE
    lw   x15, 0(x14)         # x15 = 0xFFFFFFFE
    sw   x2,  0(x14)         # overwrite: mem[1020] = 0x123
    lw   x16, 0(x14)         # x16 = 0x123
    lw   x17, -4(x14)        # x17 = 0 (mem[1016] was never written)
    sw   x2,  -8(x14)        # mem[1012] = 0x123
    lw   x18, -8(x14)        # x18 = 0x123
    sw   x4,  1000(x0)       # S-immediate with both fields non-zero
    lw   x19, 1000(x0)       # x19 = 0xFFFFFFFE
done:
    jal  x0, done
