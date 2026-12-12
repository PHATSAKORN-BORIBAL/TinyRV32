# branch.S - BEQ / BNE taken and not taken, forward and backward, negative
# operands, a loop, and full 32-bit equality. "POISON" instructions must be
# skipped; the label `fail` is only reached if a branch goes the wrong way
# (it sets x8 = -1).
#
# Expected final state (checked by tb/tb_cpu.sv):
#   x1=5 x2=5 x3=7  x8=0  x9=10 x10=0 x11=1 x12=2 x13=0 x14=3 x15=4
#   x16=15 x17=0 x18=0xFFFFFFFF x19=0xFFFFFFFF x20=0 x21=6 x22=1 x23=7
#   x24=0 x25=0 x26=0 x27=8 x28=0x80000000 x29=0 x30=0 x31=9
    .text
    .globl _start
_start:
    addi x1,  x0, 5
    addi x2,  x0, 5
    addi x3,  x0, 7
    beq  x1,  x2, L_beq_taken   # taken: 5 == 5
    addi x10, x0, 111           # POISON
L_beq_taken:
    addi x11, x0, 1             # x11 = 1
    beq  x1,  x3, fail          # not taken: 5 != 7
    addi x12, x0, 2             # x12 = 2
    bne  x1,  x3, L_bne_taken   # taken: 5 != 7
    addi x13, x0, 111           # POISON
L_bne_taken:
    addi x14, x0, 3             # x14 = 3
    bne  x1,  x2, fail          # not taken: 5 == 5
    addi x15, x0, 4             # x15 = 4

    # Backward branch: sum = 5+4+3+2+1 = 15; BNE is taken 4 times, then falls through.
    addi x16, x0, 0
    addi x17, x0, 5
loop:
    add  x16, x16, x17
    addi x17, x17, -1
    bne  x17, x0, loop          # negative branch offset

    # Negative operands.
    addi x18, x0, -1
    addi x19, x0, -1
    beq  x18, x19, L_neg_eq     # taken: -1 == -1
    addi x20, x0, 111           # POISON
L_neg_eq:
    addi x21, x0, 6             # x21 = 6
    addi x22, x0, 1
    beq  x18, x22, fail         # not taken: -1 != 1
    addi x23, x0, 7             # x23 = 7

    # Forward branch over several instructions.
    beq  x0,  x0, L_skip3       # always taken
    addi x24, x0, 111           # POISON
    addi x25, x0, 111           # POISON
    addi x26, x0, 111           # POISON
L_skip3:
    addi x27, x0, 8             # x27 = 8

    # Equality must look at all 32 bits: 0x80000000 differs from 0 only in bit 31.
    addi x28, x0, 1
    addi x29, x0, 31
dbl:
    add  x28, x28, x28
    addi x29, x29, -1
    bne  x29, x0, dbl           # after 31 doublings x28 = 0x80000000, x29 = 0
    beq  x28, x0, fail          # not taken
    bne  x28, x0, L_msb_ne      # taken
    addi x30, x0, 111           # POISON
L_msb_ne:
    addi x31, x0, 9             # x31 = 9

    # A NOT-taken branch whose offset would be misaligned must not trap.
    bne  x1,  x2, .+6           # x1 == x2: not taken, falls through
    addi x9,  x0, 10            # x9 = 10 (reached: no trap)
done:
    jal  x0, done
fail:
    addi x8,  x0, -1            # only reached on a wrong branch decision
    jal  x0, fail
