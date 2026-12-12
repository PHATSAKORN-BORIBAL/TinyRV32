// -----------------------------------------------------------------------------
// program_counter.sv  -  PC register and next-PC logic
//
//   pc_plus4  = pc + 4                 (sequential flow, JAL link value)
//   pc_target = pc + imm               (branch AND JAL target: both are
//                                       PC-relative, so one adder serves both)
//   next      = take_target ? pc_target : pc_plus4
//
// The PC only updates when `advance` is high. cpu_top drops `advance` while the
// CPU is halted or when the current instruction traps, so the PC then keeps
// pointing at the faulting instruction. Synchronous active-high reset loads
// RESET_PC.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module program_counter #(
  parameter logic [31:0] RESET_PC = 32'h0000_0000
) (
  input  logic        clk,
  input  logic        rst,
  input  logic        advance,
  input  logic        take_target,
  input  logic [31:0] imm,

  output logic [31:0] pc,
  output logic [31:0] pc_plus4,
  output logic [31:0] pc_target
);

  assign pc_plus4  = pc + 32'd4;
  assign pc_target = pc + imm;

  always_ff @(posedge clk) begin
    if (rst)          pc <= RESET_PC;
    else if (advance) pc <= take_target ? pc_target : pc_plus4;
  end

endmodule

`default_nettype wire
