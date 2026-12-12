# fibonacci.S - a small complete program: loops, LW/SW, data-dependent control.
#
#  1. Store fib(0)..fib(15) to data memory at byte address 0x100.
#  2. Sum them back with a load loop (sum = fib(17) - 1 = 1596).
#  3. Build INT_MIN = 0x80000000 by doubling 1 thirty-one times and check signed
#     SLT around the INT_MIN / INT_MAX boundary.
#  4. Store INT_MIN and INT_MAX to addresses 0 and 4.
#
# Expected final state (checked by tb/tb_cpu.sv):
#   x1=987 x2=1597 x3=320 x4=0 x5=1597 x6=320 x7=0 x8=1596 x9=610
#   x10=0x80000000 x11=0 x12=1 x13=0 x14=0x7FFFFFFF x15=1 x16=0 x17=0x80000000
#   mem[0]=0x80000000 mem[4]=0x7FFFFFFF mem[0x100+4k]=fib(k), k=0..15
    .text
    .globl _start
_start:
    # --- 1. generate and store the sequence ---------------------------------
    addi x1,  x0, 0              # a = fib(0)
    addi x2,  x0, 1              # b = fib(1)
    addi x3,  x0, 256            # ptr = 0x100
    addi x4,  x0, 16             # count
gen_loop:
    sw   x1,  0(x3)              # mem[ptr] = a
    add  x5,  x1, x2             # t = a + b
    addi x1,  x2, 0              # a = b
    addi x2,  x5, 0              # b = t
    addi x3,  x3, 4              # ptr += 4
    addi x4,  x4, -1
    bne  x4,  x0, gen_loop

    # --- 2. sum the stored values ------------------------------------------
    addi x6,  x0, 256            # ptr
    addi x7,  x0, 16             # count
    addi x8,  x0, 0              # sum
sum_loop:
    lw   x9,  0(x6)
    add  x8,  x8, x9
    addi x6,  x6, 4
    addi x7,  x7, -1
    bne  x7,  x0, sum_loop

    # --- 3. INT_MIN / INT_MAX and signed compare ---------------------------
    addi x13, x0, 77             # sentinels (overwritten with 0 below)
    addi x16, x0, 77
    addi x10, x0, 1
    addi x11, x0, 31
dbl_loop:
    add  x10, x10, x10
    addi x11, x11, -1
    bne  x11, x0, dbl_loop       # x10 = 0x80000000
    slt  x12, x10, x0            # x12 = 1  (INT_MIN < 0)
    slt  x13, x0,  x10           # x13 = 0  (0 < INT_MIN is false)
    addi x14, x10, -1            # x14 = 0x7FFFFFFF (wraps)
    slt  x15, x10, x14           # x15 = 1  (INT_MIN < INT_MAX)
    slt  x16, x14, x10           # x16 = 0
    addi x17, x14, 1             # x17 = 0x80000000 (wraps back)

    # --- 4. store the boundary values --------------------------------------
    sw   x10, 0(x0)
    sw   x14, 4(x0)
done:
    jal  x0,  done
