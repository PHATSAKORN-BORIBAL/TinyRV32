// -----------------------------------------------------------------------------
// tb_alu.sv - self-checking testbench for alu.sv
//
//  * directed vectors for every operation, including wrap-around, signed
//    overflow corners (INT_MIN / INT_MAX) and the zero flag
//  * undefined operation codes must yield 0
//  * 20000 constrained-random vectors checked against reference formulas that
//    are deliberately written differently from the RTL (33-bit add, two's
//    complement subtract, De Morgan logic, sign-split compare)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_alu;
  import tinyrv32_pkg::*;
  `include "tb_util.svh"

  logic [31:0] a, b;
  logic [2:0]  op_raw;
  alu_op_e     op;
  logic [31:0] result;
  logic        zero;

  assign op = alu_op_e'(op_raw);

  alu dut (.a(a), .b(b), .op(op), .result(result), .zero(zero));

  localparam logic [31:0] INT_MIN = 32'h8000_0000;
  localparam logic [31:0] INT_MAX = 32'h7FFF_FFFF;

  // Apply one vector and check result and zero flag.
  task automatic vec(input string what, input logic [2:0] o,
                     input logic [31:0] ia, input logic [31:0] ib,
                     input logic [31:0] expected);
    op_raw = o; a = ia; b = ib;
    #1;
    check_eq({what, " result"}, result, expected);
    check_eq({what, " zero"}, {31'd0, zero}, {31'd0, (expected == 32'd0)});
  endtask

  // Independent reference model (different formulation from alu.sv).
  function automatic logic [31:0] ref_alu(input logic [2:0] o,
                                          input logic [31:0] x, input logic [31:0] y);
    logic [32:0] wide;
    logic        slt_bit;
    case (o)
      3'd0: begin wide = {1'b0, x} + {1'b0, y}; return wide[31:0]; end
      3'd1: return x + (~y) + 32'd1;                       // two's complement
      3'd2: return ~(~x | ~y);                             // De Morgan AND
      3'd3: return ~(~x & ~y);                             // De Morgan OR
      3'd4: return (x | y) & ~(x & y);                     // XOR
      3'd5: begin
        if (x[31] != y[31]) slt_bit = x[31];               // signs differ: negative one is smaller
        else                slt_bit = (x[30:0] < y[30:0]); // same sign: compare magnitudes
        return {31'd0, slt_bit};
      end
      default: return 32'd0;
    endcase
  endfunction

  // Operand generator biased towards corner values.
  function automatic logic [31:0] pick();
    logic [31:0] r, v;
    r = rnd32();
    v = rnd32();
    case (r[2:0])
      3'd0:    return 32'd0;
      3'd1:    return 32'hFFFF_FFFF;
      3'd2:    return INT_MIN;
      3'd3:    return INT_MAX;
      3'd4:    return {28'd0, v[3:0]};
      default: return v;
    endcase
  endfunction

  integer i;
  logic [2:0] ro;
  logic [31:0] ra, rb;

  initial begin
    tb_begin("tb_alu");

    // ---- ADD -------------------------------------------------------------
    vec("ADD 0+0",              3'd0, 32'd0,        32'd0,        32'd0);
    vec("ADD 5+10",             3'd0, 32'd5,        32'd10,       32'd15);
    vec("ADD -5+3",             3'd0, 32'hFFFF_FFFB, 32'd3,       32'hFFFF_FFFE);
    vec("ADD -1+1 wraps to 0",  3'd0, 32'hFFFF_FFFF, 32'd1,       32'd0);
    vec("ADD INT_MAX+1",        3'd0, INT_MAX,      32'd1,        INT_MIN);
    vec("ADD INT_MIN+INT_MIN",  3'd0, INT_MIN,      INT_MIN,      32'd0);

    // ---- SUB -------------------------------------------------------------
    vec("SUB 10-5",             3'd1, 32'd10,       32'd5,        32'd5);
    vec("SUB 5-10",             3'd1, 32'd5,        32'd10,       32'hFFFF_FFFB);
    vec("SUB 5-5 is zero",      3'd1, 32'd5,        32'd5,        32'd0);
    vec("SUB 0-1",              3'd1, 32'd0,        32'd1,        32'hFFFF_FFFF);
    vec("SUB INT_MIN-1",        3'd1, INT_MIN,      32'd1,        INT_MAX);
    vec("SUB INT_MAX-(-1)",     3'd1, INT_MAX,      32'hFFFF_FFFF, INT_MIN);
    vec("SUB x-x (all ones)",   3'd1, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'd0);
    vec("SUB differ in bit 31 only", 3'd1, INT_MIN, 32'd0,        INT_MIN);

    // ---- AND / OR / XOR --------------------------------------------------
    vec("AND mixed",            3'd2, 32'hF0F0_F0F0, 32'hFF00_FF00, 32'hF000_F000);
    vec("AND with 0",           3'd2, 32'hFFFF_FFFF, 32'd0,       32'd0);
    vec("AND with all ones",    3'd2, 32'h1234_5678, 32'hFFFF_FFFF, 32'h1234_5678);
    vec("OR mixed",             3'd3, 32'hF0F0_F0F0, 32'hFF00_FF00, 32'hFFF0_FFF0);
    vec("OR with 0",            3'd3, 32'h1234_5678, 32'd0,       32'h1234_5678);
    vec("OR 0|0",               3'd3, 32'd0,         32'd0,       32'd0);
    vec("XOR mixed",            3'd4, 32'hF0F0_F0F0, 32'hFF00_FF00, 32'h0FF0_0FF0);
    vec("XOR x^x",              3'd4, 32'hDEAD_BEEF, 32'hDEAD_BEEF, 32'd0);
    vec("XOR with all ones",    3'd4, 32'h1234_5678, 32'hFFFF_FFFF, 32'hEDCB_A987);

    // ---- SLT (signed) ----------------------------------------------------
    vec("SLT 1<2",                  3'd5, 32'd1,         32'd2,        32'd1);
    vec("SLT 2<1",                  3'd5, 32'd2,         32'd1,        32'd0);
    vec("SLT 5<5",                  3'd5, 32'd5,         32'd5,        32'd0);
    vec("SLT -1<0",                 3'd5, 32'hFFFF_FFFF, 32'd0,        32'd1);
    vec("SLT 0<-1",                 3'd5, 32'd0,         32'hFFFF_FFFF, 32'd0);
    vec("SLT -5<-4",                3'd5, 32'hFFFF_FFFB, 32'hFFFF_FFFC, 32'd1);
    vec("SLT -4<-5",                3'd5, 32'hFFFF_FFFC, 32'hFFFF_FFFB, 32'd0);
    vec("SLT INT_MIN<INT_MAX",      3'd5, INT_MIN,       INT_MAX,      32'd1);
    vec("SLT INT_MAX<INT_MIN",      3'd5, INT_MAX,       INT_MIN,      32'd0);
    vec("SLT INT_MIN<0",            3'd5, INT_MIN,       32'd0,        32'd1);
    vec("SLT 0<INT_MIN",            3'd5, 32'd0,         INT_MIN,      32'd0);
    vec("SLT -1<INT_MIN",           3'd5, 32'hFFFF_FFFF, INT_MIN,      32'd0);
    vec("SLT INT_MIN<-1",           3'd5, INT_MIN,       32'hFFFF_FFFF, 32'd1);
    vec("SLT INT_MIN<INT_MIN",      3'd5, INT_MIN,       INT_MIN,      32'd0);

    // ---- undefined operation codes produce 0 -----------------------------
    vec("op 6 -> 0",            3'd6, 32'hFFFF_FFFF, 32'h1234_5678, 32'd0);
    vec("op 7 -> 0",            3'd7, 32'hFFFF_FFFF, 32'h1234_5678, 32'd0);

    // ---- constrained random vs reference model ---------------------------
    for (i = 0; i < 20000; i = i + 1) begin
      ro = rnd32() % 8;
      ra = pick();
      rb = pick();
      op_raw = ro; a = ra; b = rb;
      #1;
      check_eq($sformatf("random op%0d a=%08h b=%08h result", ro, ra, rb),
               result, ref_alu(ro, ra, rb));
      check_eq($sformatf("random op%0d a=%08h b=%08h zero", ro, ra, rb),
               {31'd0, zero}, {31'd0, (ref_alu(ro, ra, rb) == 32'd0)});
    end

    tb_end();
  end

endmodule
