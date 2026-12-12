# jump.S - JAL: link value (PC+4), forward / backward / long jumps, JAL x0
# (no link), link into a high register, and a call-style jump-and-return-path
# built from two JALs. Gaps between code are either POISON instructions or
# zero words (illegal instructions): executing any of them would be visible.
#
# Expected final state (checked by tb/tb_cpu.sv). Link values are the address
# of the JAL plus 4 (see the addresses in programs/jump.hex):
#   x1=0x10 x2=0x1C x4=0x38 x5=0x44 x6=0x1E0 x31=0x48
#   x10=0 x11=1 x12=0 x13=2 x14=0 x15=2 x17=9 x19=3 x20=4, final pc = 0x1E0
# Every other register stays 0.
    .text
    .globl _start
_start:
    jal  x0,  L_main            # skip over the far-backward-jump target block

L_back_far:                      # reached by a long BACKWARD jump from L_far
    addi x20, x0, 4             # x20 = 4
    jal  x0,  L_done            # long forward jump to the end

L_main:
    jal  x1,  L1                # x1 = address of next instruction; forward jump
    addi x10, x0, 111           # POISON
L1:
    addi x11, x0, 1             # x11 = 1
    jal  x2,  L2                # forward jump over two POISON instructions
    addi x12, x0, 111           # POISON
    addi x12, x0, 111           # POISON
L2:
    addi x13, x0, 2             # x13 = 2
    jal  x0,  L3                # JAL x0: jumps but writes no link
    addi x14, x0, 111           # POISON
L3:
    add  x15, x0, x13           # x15 = 2 (x0 still reads 0)

    # Short backward jump: jump forward past a block, then jump back into it.
    jal  x4,  L_fwd
L_back:
    addi x17, x0, 9             # x17 = 9
    jal  x0,  L_end
L_fwd:
    jal  x5,  L_back            # backward jump, x5 = link
L_end:

    # Long forward jump over 100 zero (illegal) words, link in x31.
    jal  x31, L_far
    .fill 100, 4, 0
L_far:
    addi x19, x0, 3             # x19 = 3
    jal  x6,  L_back_far        # long backward jump, x6 = link
L_done:
done:
    jal  x0,  done
