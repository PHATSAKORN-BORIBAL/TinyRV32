// -----------------------------------------------------------------------------
// control_unit.sv  -  main control / ALU control
//
// Maps the decoded instruction identity to datapath control signals.
// INSN_ILLEGAL drives every side-effecting signal low, so an unsupported
// instruction can never write a register, write memory or redirect the PC
// even before the CPU-level trap logic gates it.
//
//   insn   reg_write alu_src_imm alu_op  imm_sel mem_read mem_write wb_sel  br_eq br_ne jump
//   R-type     1         0       per-op    (I)      0         0      ALU      0     0     0
//   OP-IMM     1         1       per-op     I       0         0      ALU      0     0     0
//   LW         1         1       ADD        I       1         0      MEM      0     0     0
//   SW         0         1       ADD        S       0         1      (ALU)    0     0     0
//   BEQ        0         0       SUB        B       0         0      (ALU)    1     0     0
//   BNE        0         0       SUB        B       0         0      (ALU)    0     1     0
//   JAL        1         0       ADD        J       0         0      PC+4     0     0     1
//   ILLEGAL    0         0       ADD       (I)      0         0      ALU      0     0     0
//
// Signals shown in (parentheses) are don't-care for that instruction; the
// table above lists the value this implementation actually drives.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module control_unit
  import tinyrv32_pkg::*;
(
  input  insn_e       insn,

  output logic        reg_write,     // write rd in the register file
  output logic        alu_src_imm,   // 1: ALU operand B = immediate, 0: rs2
  output alu_op_e     alu_op,
  output imm_sel_e    imm_sel,
  output logic        mem_read,      // LW
  output logic        mem_write,     // SW
  output wb_sel_e     wb_sel,
  output logic        branch_eq,     // BEQ
  output logic        branch_ne,     // BNE
  output logic        jump           // JAL
);

  always_comb begin
    // Safe defaults: no architectural side effects.
    reg_write   = 1'b0;
    alu_src_imm = 1'b0;
    alu_op      = ALU_ADD;
    imm_sel     = IMM_I;
    mem_read    = 1'b0;
    mem_write   = 1'b0;
    wb_sel      = WB_ALU;
    branch_eq   = 1'b0;
    branch_ne   = 1'b0;
    jump        = 1'b0;

    case (insn)
      // ---- R-type ---------------------------------------------------------
      INSN_ADD: begin reg_write = 1'b1; alu_op = ALU_ADD; end
      INSN_SUB: begin reg_write = 1'b1; alu_op = ALU_SUB; end
      INSN_AND: begin reg_write = 1'b1; alu_op = ALU_AND; end
      INSN_OR:  begin reg_write = 1'b1; alu_op = ALU_OR;  end
      INSN_XOR: begin reg_write = 1'b1; alu_op = ALU_XOR; end
      INSN_SLT: begin reg_write = 1'b1; alu_op = ALU_SLT; end

      // ---- I-type ALU -----------------------------------------------------
      INSN_ADDI: begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_ADD; imm_sel = IMM_I; end
      INSN_ANDI: begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_AND; imm_sel = IMM_I; end
      INSN_ORI:  begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_OR;  imm_sel = IMM_I; end
      INSN_XORI: begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_XOR; imm_sel = IMM_I; end
      INSN_SLTI: begin reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_SLT; imm_sel = IMM_I; end

      // ---- Load / store ---------------------------------------------------
      INSN_LW: begin
        reg_write = 1'b1; alu_src_imm = 1'b1; alu_op = ALU_ADD; imm_sel = IMM_I;
        mem_read  = 1'b1; wb_sel = WB_MEM;
      end
      INSN_SW: begin
        alu_src_imm = 1'b1; alu_op = ALU_ADD; imm_sel = IMM_S;
        mem_write   = 1'b1;
      end

      // ---- Branches (ALU computes rs1 - rs2, `zero` decides) --------------
      INSN_BEQ: begin alu_op = ALU_SUB; imm_sel = IMM_B; branch_eq = 1'b1; end
      INSN_BNE: begin alu_op = ALU_SUB; imm_sel = IMM_B; branch_ne = 1'b1; end

      // ---- Jump -----------------------------------------------------------
      INSN_JAL: begin
        reg_write = 1'b1; imm_sel = IMM_J; wb_sel = WB_PC4; jump = 1'b1;
      end

      default: begin
        // INSN_ILLEGAL (and any undefined enum value): keep the safe defaults.
      end
    endcase
  end

endmodule

`default_nettype wire
