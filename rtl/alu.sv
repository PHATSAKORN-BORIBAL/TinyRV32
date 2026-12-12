// -----------------------------------------------------------------------------
// alu.sv  -  32-bit combinational ALU
//
// ADD / SUB wrap modulo 2^32. SLT is a *signed* compare (RISC-V SLT/SLTI).
// `zero` is high when the result is all zeros; branches use SUB + zero.
// Undefined op codes (6, 7) produce 0 so they can never act as a valid op.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module alu
  import tinyrv32_pkg::*;
(
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  alu_op_e     op,
  output logic [31:0] result,
  output logic        zero
);

  always_comb begin
    case (op)
      ALU_ADD: result = a + b;
      ALU_SUB: result = a - b;
      ALU_AND: result = a & b;
      ALU_OR : result = a | b;
      ALU_XOR: result = a ^ b;
      ALU_SLT: result = {31'd0, ($signed(a) < $signed(b))};
      default: result = 32'd0;
    endcase
  end

  assign zero = (result == 32'd0);

endmodule

`default_nettype wire
