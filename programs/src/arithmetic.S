# arithmetic.S - R-type and I-type ALU instructions, immediates, x0 behaviour.
#
# Registers whose expected result is 0 are pre-loaded with the sentinel 77 so
# that "instruction never executed" is distinguishable from "result is 0".
#
# Expected final state (checked by tb/tb_cpu.sv):
#   x1=5  x2=10 x3=15 x4=5  x5=0xFFFFFFFB x6=0  x7=15 x8=15 x9=1 x10=0
#   x11=1 x12=0xFFFFFFFF x13=0xF0 x14=0x75 x15=0xFFFFFFFA x16=1 x17=0
#   x18=0x7FF x19=0xFFFFF800 x20=4 x21=10 x22=5 x23=0xFFFFFFFB x24=5
#   x25=1 x26=0 x27=0x800 x28=0xFFFFF7FF x29=0 x30=0xFFFFFFFF x31=0xFFFFF800
    .text
    .globl _start
_start:
    addi x6,  x0, 77          # sentinels (overwritten with 0 below)
    addi x10, x0, 77
    addi x17, x0, 77
    addi x26, x0, 77
    addi x29, x0, 77

    addi x1,  x0, 5          # x1  = 5
    addi x2,  x0, 10         # x2  = 10
    add  x3,  x1, x2         # x3  = 15
    sub  x4,  x2, x1         # x4  = 5
    sub  x5,  x1, x2         # x5  = -5 = 0xFFFFFFFB
    and  x6,  x1, x2         # x6  = 0b0101 & 0b1010 = 0
    or   x7,  x1, x2         # x7  = 15
    xor  x8,  x1, x2         # x8  = 15
    slt  x9,  x1, x2         # x9  = 1   (5 < 10)
    slt  x10, x2, x1         # x10 = 0   (10 < 5 is false)
    slt  x11, x5, x1         # x11 = 1   (-5 < 5, signed compare)
    addi x12, x0, -1         # x12 = 0xFFFFFFFF (sign-extended immediate)
    andi x13, x12, 0x0F0     # x13 = 0x000000F0
    ori  x14, x1, 0x70       # x14 = 0x00000075
    xori x15, x1, -1         # x15 = 0xFFFFFFFA  (xori with -1 is bitwise NOT)
    slti x16, x5, -4         # x16 = 1   (-5 < -4)
    slti x17, x1, -4         # x17 = 0   (5 < -4 is false)
    addi x18, x0, 2047       # x18 = 0x7FF      (largest 12-bit immediate)
    addi x19, x0, -2048      # x19 = 0xFFFFF800 (smallest 12-bit immediate)
    add  x20, x12, x1        # x20 = 0xFFFFFFFF + 5 = 4 (wraps modulo 2^32)
    addi x0,  x0, 123        # write to x0 must be discarded
    add  x21, x0, x2         # x21 = 10  (proves x0 still reads 0)
    add  x22, x0, x1         # x22 = 5
    sub  x23, x0, x1         # x23 = 0 - 5 = 0xFFFFFFFB
    xor  x24, x2, x3         # x24 = 10 ^ 15 = 5
    slt  x25, x19, x18       # x25 = 1   (-2048 < 2047)
    slt  x26, x1, x1         # x26 = 0   (equal operands)
    addi x27, x18, 1         # x27 = 0x800 (2048, beyond one 12-bit immediate)
    addi x28, x19, -1        # x28 = 0xFFFFF7FF (-2049)
    slti x29, x19, -2048     # x29 = 0   (-2048 < -2048 is false)
    ori  x30, x0, -1         # x30 = 0xFFFFFFFF (sign-extended immediate for OR)
    andi x31, x12, -2048     # x31 = 0xFFFFF800 (sign-extended immediate for AND)
done:
    jal  x0, done            # halt idiom: jump to self
